-- Provisional fee inputs supplied by project coordinator, not institutional approval.
-- Keep every new fee disabled. Upgrade code is a separate alternative, not a stacked admission charge.
do $$
declare old_policy uuid; new_policy uuid;
begin
 if exists(select 1 from nimena_v2.tariffs where enabled) or exists(select 1 from nimena_v2.subscription_policies where enabled) then raise exception 'Active tariff policy requires separate institutional review'; end if;
 if exists(select 1 from nimena_v2.subscription_policies where version=2) then raise exception 'Version 2 already exists'; end if;
 select id into strict old_policy from nimena_v2.subscription_policies where version=1;
 insert into nimena_v2.subscription_policies(version,half_month,half_day,enabled,effective_from,authority,source_note)
 select 2,half_month,half_day,false,null,null,'Provisional development inputs: Fellow annual rate NGN 10000; other rates retained from v1. July 1 renewal; January 1 half-rate cutoff pending confirmation. No live billing authority.'
 from nimena_v2.subscription_policies where id=old_policy returning id into new_policy;
 insert into nimena_v2.subscription_rates(policy_id,grade,annual_kobo,exempt)
 select new_policy,grade,annual_kobo,exempt from nimena_v2.subscription_rates where policy_id=old_policy and grade<>'fellow';
 insert into nimena_v2.subscription_rates(policy_id,grade,annual_kobo,exempt) values(new_policy,'fellow',1000000,false);
 insert into nimena_v2.tariffs(grade,fee_code,amount_kobo,timing,currency,effective_from,authority,enabled)
 select g.grade,f.code,500000,f.timing,'NGN',null,null,false
 from (values ('student'),('graduate'),('associate'),('corporate')) g(grade)
 cross join (values ('PROVISIONAL_APPLICATION','initial'),('PROVISIONAL_ADMISSION','post_approval'),('PROVISIONAL_UPGRADE','post_approval')) f(code,timing)
 where not exists(select 1 from nimena_v2.tariffs t where t.grade=g.grade and t.fee_code=f.code);
 if (select count(*) from nimena_v2.tariffs where fee_code in ('PROVISIONAL_APPLICATION','PROVISIONAL_ADMISSION','PROVISIONAL_UPGRADE') and grade in ('student','graduate','associate','corporate') and amount_kobo=500000 and not enabled and effective_from is null)=12 is not true then raise exception 'Provisional tariff verification failed'; end if;
 if (select count(*) from nimena_v2.subscription_rates where policy_id=new_policy)<>6 then raise exception 'Subscription rates incomplete'; end if;
end $$;