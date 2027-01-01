
-- Controlled fee gates and renewal invoice generation. No real billing or official standing changes.
create function nimena_v2.case_fee_paid(p_case uuid,p_kind text) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from nimena_v2.cases c join nimena_v2.case_fee_test_invoices i on i.case_id=c.id and i.kind=p_kind and i.grade=c.grade and i.payer_id=c.applicant_id and i.state='verified' and i.receipt_reference is not null and i.provider_id is not null and i.paid_at is not null where c.id=p_case and c.test_only and c.discarded_at is null);
$$;
create function nimena_v2.enforce_case_fee_stage() returns trigger language plpgsql set search_path='' as $$
begin
 if new.test_only and new.grade in ('student','graduate','associate','corporate','fellow') and new.stage is distinct from old.stage then
 if new.stage in ('submitted','screening','committee_review','committee_chair','board_review','board_chair','national_chair','council','final_list','conditions','active') and not nimena_v2.case_fee_paid(old.id,'application') then raise exception 'Verified sandbox application fee required';end if;
 if new.stage='active' and not nimena_v2.case_fee_paid(old.id,'admission') then raise exception 'Verified sandbox admission or upgrade fee required';end if;
 end if;
 return new;
end $$;
create trigger enforce_case_fee_stage before update of stage on nimena_v2.cases for each row execute function nimena_v2.enforce_case_fee_stage();
create function nimena_v2.enforce_case_fee_clearance() returns trigger language plpgsql set search_path='' as $$
begin
 if new.kind='final_finance' and new.revoked_at is null and exists(select 1 from nimena_v2.cases c where c.id=new.case_id and c.test_only and c.grade in ('student','graduate','associate','corporate','fellow')) and (not nimena_v2.case_fee_paid(new.case_id,'application') or not nimena_v2.case_fee_paid(new.case_id,'admission')) then raise exception 'Both sandbox fee receipts must be verified before Finance clearance';end if;
 return new;
end $$;
create trigger enforce_case_fee_clearance before insert or update on nimena_v2.clearances for each row execute function nimena_v2.enforce_case_fee_clearance();
-- Upgrade uses the target-grade provisional upgrade fee instead of a separate admission fee.
-- Fellow continues to use its documented assessment and admission tariffs.
create function nimena_v2.case_fee_for_case(p_case uuid,p_kind text) returns nimena_v2.tariffs language plpgsql stable set search_path='' as $$
declare c nimena_v2.cases%rowtype;t nimena_v2.tariffs%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case;
 if p_kind='admission' and c.grade in ('student','graduate','associate','corporate') and exists(select 1 from nimena_v2.register r where r.user_id=c.applicant_id and r.case_id<>c.id and r.grade<>c.grade and r.membership_number like 'TEST-V2-%') then
 select * into strict t from nimena_v2.tariffs where grade=c.grade and fee_code='PROVISIONAL_UPGRADE' and not enabled and effective_from is null and currency='NGN' and amount_kobo>0 and timing='post_approval';
 return t;
 end if;
 return nimena_v2.case_fee_test_tariff(c.grade,p_kind);
exception when no_data_found then return null;
end $$;
create function nimena_v2.case_fee_revoke_reversed() returns trigger language plpgsql set search_path='' as $$
begin
 if new.state='reversed' and old.state is distinct from 'reversed' then
 update nimena_v2.clearances set revoked_at=now() where case_id=new.case_id and kind='final_finance' and revoked_at is null;
 end if;
 return new;
end $$;
create trigger case_fee_revoke_reversed after update of state on nimena_v2.case_fee_test_invoices for each row execute function nimena_v2.case_fee_revoke_reversed();
revoke all on function nimena_v2.case_fee_paid(uuid,text),nimena_v2.enforce_case_fee_stage(),nimena_v2.enforce_case_fee_clearance(),nimena_v2.case_fee_for_case(uuid,text),nimena_v2.case_fee_revoke_reversed() from public,anon,authenticated;
-- Renewal invoices are generated in the unpaid state; checkout initialization requires the member.
alter table nimena_v2.subscription_test_invoices drop constraint subscription_test_invoices_state_check;
alter table nimena_v2.subscription_test_invoices add constraint subscription_test_invoices_state_check check(state in ('unpaid','initializing','ready','initialization_unknown','failed','abandoned','verified','reversed'));
create function nimena_v2.generate_subscription_test_invoices() returns integer language plpgsql security definer set search_path='' as $$
declare d date:=(now() at time zone 'Africa/Lagos')::date;y integer;p nimena_v2.subscription_policies%rowtype;n integer;
begin
 y:=extract(year from d)::integer-case when extract(month from d)<7 then 1 else 0 end;
 select * into p from nimena_v2.subscription_policies where not enabled order by version desc limit 1;
 if not found or exists(select 1 from nimena_v2.subscription_policies where enabled) then return 0;end if;
 insert into nimena_v2.subscription_test_invoices(user_id,case_id,policy_id,period_start,period_end,due_date,membership_number,grade,amount_kobo,payer_email,state)
 select r.user_id,r.case_id,p.id,(q.quote->>'period_start')::date,(q.quote->>'period_end')::date,(q.quote->>'due_date')::date,r.membership_number,r.grade,(q.quote->>'amount_kobo')::bigint,u.email,'unpaid'
 from nimena_v2.register r join nimena_v2.cases c on c.id=r.case_id and c.test_only and c.stage='active' and c.applicant_id=r.user_id and c.discarded_at is null
 join nimena_v2.test_access a on a.user_id=r.user_id and a.enabled join auth.users u on u.id=r.user_id and u.email_confirmed_at is not null and not u.is_anonymous and u.email is not null and (u.banned_until is null or u.banned_until<=now())
 cross join lateral (select nimena_v2.subscription_quote(p.id,r.grade,least(r.effective_date,d),y) quote) q
 where r.membership_number like 'TEST-V2-%' and r.effective_date<=d and q.quote->>'status'='estimate' and (q.quote->>'amount_kobo')::bigint>0
 on conflict(user_id,period_start) do nothing;
 get diagnostics n=row_count;return n;
end $$;
revoke all on function nimena_v2.generate_subscription_test_invoices() from public,anon,authenticated;
-- Generate daily at 00:05 WAT, including 1 July. No gateway calls or email sends.
select cron.schedule('nimena-v2-subscription-sandbox-renewals','5 23 * * *',$job$select nimena_v2.generate_subscription_test_invoices();$job$);
CREATE OR REPLACE FUNCTION nimena_v2.case_fee_test_reserve(p_case uuid, p_version integer, p_kind text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor();c nimena_v2.cases%rowtype;t nimena_v2.tariffs%rowtype;i nimena_v2.case_fee_test_invoices%rowtype;mail text;fresh boolean:=false;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.applicant_id is distinct from actor or c.initiator_id<>actor or c.intake<>'application' or not c.test_only or c.discarded_at is not null or c.grade='honorary' or not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Owned controlled application required';end if;
 if not coalesce(nimena_v2.case_fee_test_allowed(c.id,c.version,p_kind,c.stage),false) then raise exception 'Fee not due at this stage';end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and enabled) then raise exception 'Live fee requires separate processing';end if;
 t:=nimena_v2.case_fee_for_case(c.id,p_kind);
 if t.id is null then raise exception 'No configured sandbox tariff';end if;
 select * into i from nimena_v2.case_fee_test_invoices where case_id=c.id and kind=p_kind;
 if found then
 if i.grade<>c.grade or i.payer_id<>actor then raise exception 'Existing invoice needs Finance review after grade change';end if;
 else
 select email into mail from auth.users where id=actor;
 if mail is null then raise exception 'Verified payer email required';end if;
 insert into nimena_v2.case_fee_test_invoices(case_id,case_version,payer_id,payer_email,grade,kind,tariff_id,fee_code,amount_kobo,currency)
 values(c.id,c.version,actor,mail,c.grade,p_kind,t.id,t.fee_code,t.amount_kobo,t.currency) returning * into i;
 fresh:=true;
 end if;
 return jsonb_build_object('reference',i.reference,'amount_kobo',i.amount_kobo,'currency',i.currency,'email',i.payer_email,'state',i.state,'checkout_url',i.checkout_url,'fresh',fresh);
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.case_fee_test_workspace(p_case uuid, p_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; owner_access boolean; finance_access boolean;k text;t nimena_v2.tariffs%rowtype;i nimena_v2.case_fee_test_invoices%rowtype;out_json jsonb:='[]'::jsonb;
begin
 select * into c from nimena_v2.cases where id=p_case and version=p_version and test_only and discarded_at is null;
 if not found then raise exception 'Current controlled case required';end if;
 owner_access:=coalesce(c.applicant_id=actor and c.initiator_id=actor and c.intake='application',false);
 finance_access:=nimena_v2.can_finance_case(p_case,p_version);
 if not owner_access and not finance_access then raise exception 'Owned application or assigned Finance required';end if;
 if c.grade='honorary' then return '[]'::jsonb;end if;
 foreach k in array array['application','admission'] loop
 t:=nimena_v2.case_fee_for_case(c.id,k);
 select * into i from nimena_v2.case_fee_test_invoices where case_id=c.id and kind=k;
 out_json:=out_json||jsonb_build_array(jsonb_build_object('kind',k,'fee_code',t.fee_code,'amount_kobo',t.amount_kobo,'can_checkout',owner_access and t.id is not null and coalesce(nimena_v2.case_fee_test_allowed(c.id,c.version,k,c.stage),false) and (i.id is null or i.grade=c.grade),'grade_changed',i.id is not null and i.grade<>c.grade,
 'invoice',case when i.id is not null then jsonb_build_object('reference',i.reference,'case_version',i.case_version,'grade',i.grade,'fee_code',i.fee_code,'amount_kobo',i.amount_kobo,'state',i.state,'receipt_reference',i.receipt_reference,'paid_at',i.paid_at,'verified_at',i.verified_at,'checkout_url',case when owner_access and i.grade=c.grade and i.state='ready' and nimena_v2.case_fee_test_allowed(c.id,c.version,k,c.stage) then i.checkout_url else null end) else null end));
 end loop;
 return out_json;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.subscription_test_reserve()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor();m nimena_v2.register%rowtype;p nimena_v2.subscription_policies%rowtype;i nimena_v2.subscription_test_invoices%rowtype;q jsonb;d date:=(now() at time zone 'Africa/Lagos')::date;y integer;fresh boolean:=false;mail text;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'MFA required';end if;
 select r.* into m from nimena_v2.register r join nimena_v2.cases c on c.id=r.case_id where r.user_id=actor and c.test_only and c.stage='active' and c.applicant_id=actor and r.effective_date<=d and r.membership_number like 'TEST-V2-%' for update of r;
 if not found then raise exception 'Activated fictional test membership required';end if;
 y:=extract(year from d)::integer-case when extract(month from d)<7 then 1 else 0 end;
 select * into i from nimena_v2.subscription_test_invoices where user_id=actor and period_start=make_date(y,7,1);
 if not found then
 select * into p from nimena_v2.subscription_policies order by version desc limit 1;
 q:=nimena_v2.subscription_quote(p.id,m.grade,m.effective_date,y);
 if q->>'status'<>'estimate' or coalesce((q->>'amount_kobo')::bigint,0)<=0 then raise exception 'No applicable sandbox rate';end if;
 select email into mail from auth.users where id=actor;
 if mail is null then raise exception 'Verified payer email required';end if;
 insert into nimena_v2.subscription_test_invoices(user_id,case_id,policy_id,period_start,period_end,due_date,membership_number,grade,amount_kobo,payer_email)
 values(actor,m.case_id,p.id,(q->>'period_start')::date,(q->>'period_end')::date,(q->>'due_date')::date,m.membership_number,m.grade,(q->>'amount_kobo')::bigint,mail) returning * into i;
 fresh:=true;
 elsif i.state='unpaid' then
 update nimena_v2.subscription_test_invoices set state='initializing' where id=i.id returning * into i;
 fresh:=true;
 end if;
 return jsonb_build_object('reference',i.reference,'amount_kobo',i.amount_kobo,'currency',i.currency,'email',i.payer_email,'state',i.state,'checkout_url',i.checkout_url,'fresh',fresh);
end $function$
;

notify pgrst,'reload schema';