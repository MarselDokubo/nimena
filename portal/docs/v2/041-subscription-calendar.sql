
-- Annual subscriptions: versioned draft rates and calendar policy, separate from admission tariffs.
-- User-supplied amounts; January 1 half-rate boundary is provisional. No charging authority.
create table nimena_v2.subscription_policies(
 id uuid primary key default gen_random_uuid(),
 version integer not null unique check(version>0),
 half_month integer not null check(half_month between 1 and 12),
 half_day integer not null check(half_day between 1 and 31),
 enabled boolean not null default false,
 effective_from date, authority text,
 source_note text not null,
 check(not enabled or (effective_from is not null and length(btrim(coalesce(authority,'')))>=3)),
 check(half_month between 1 and 6),
 check(half_day<=extract(day from (make_date(2025,half_month,1)+interval '1 month - 1 day')))
);
create table nimena_v2.subscription_rates(
 policy_id uuid not null references nimena_v2.subscription_policies(id),
 grade text not null check(grade in ('student','graduate','associate','corporate','fellow','honorary')),
 annual_kobo bigint not null check(annual_kobo>=0 and annual_kobo%2=0),
 exempt boolean not null default false,
 primary key(policy_id,grade),
 check(not exempt or annual_kobo=0)
);
alter table nimena_v2.subscription_policies enable row level security;
alter table nimena_v2.subscription_rates enable row level security;
revoke all on nimena_v2.subscription_policies,nimena_v2.subscription_rates from public,anon,authenticated;
with p as (
 insert into nimena_v2.subscription_policies(version,half_month,half_day,source_note)
 values(1,1,1,'Stakeholder rates relayed 2026-12-10; July 1 renewal; January 1 half-rate cutoff proposed, pending approval. Honorary exempt by default under workflow guide.') returning id
)
insert into nimena_v2.subscription_rates(policy_id,grade,annual_kobo,exempt)
select p.id,r.grade,r.amount,r.exempt from p cross join (values
 ('student',300000::bigint,false),('graduate',800000::bigint,false),
 ('associate',700000::bigint,false),('corporate',1000000::bigint,false),('honorary',0::bigint,true)
) r(grade,amount,exempt);
create function nimena_v2.subscription_quote(p_policy uuid,p_grade text,p_admitted date,p_year integer) returns jsonb
language plpgsql stable set search_path='' as $$
declare p nimena_v2.subscription_policies%rowtype;r nimena_v2.subscription_rates%rowtype;start_date date;end_date date;cutoff date;half boolean;due_date date;amount bigint;
begin
 if p_year is null or p_year not between 2000 and 2200 or p_admitted is null then raise exception 'Valid admission date and subscription year required';end if;
 select * into p from nimena_v2.subscription_policies where id=p_policy;
 if not found then raise exception 'Unknown subscription policy';end if;
 start_date:=make_date(p_year,7,1);end_date:=make_date(p_year+1,7,1);
 cutoff:=make_date(p_year+1,p.half_month,p.half_day);
 if p_admitted>=end_date then raise exception 'Member not yet admitted in this subscription year';end if;
 select * into r from nimena_v2.subscription_rates where policy_id=p.id and grade=p_grade;
 if not found then return jsonb_build_object('status','rate_missing','grade',p_grade,'period_start',start_date,'period_end',end_date-1,'renewal_due',end_date,'policy_version',p.version,'billing_enabled',false);end if;
 half:=p_admitted>=cutoff and p_admitted<end_date and not r.exempt;
 due_date:=greatest(start_date,p_admitted);
 amount:=case when half then r.annual_kobo/2 else r.annual_kobo end;
 return jsonb_build_object('status',case when r.exempt then 'exempt' else 'estimate' end,'grade',p_grade,'annual_kobo',r.annual_kobo,'amount_kobo',amount,'half_rate',half,'period_start',start_date,'period_end',end_date-1,'due_date',due_date,'renewal_due',end_date,'half_rate_cutoff',cutoff,'policy_version',p.version,'billing_enabled',p.enabled and coalesce(p.effective_from<=due_date,false));
end $$;
revoke all on function nimena_v2.subscription_quote(uuid,text,date,integer) from public,anon,authenticated;
create function nimena_v2.subscription_workspace() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); p nimena_v2.subscription_policies%rowtype;m nimena_v2.register%rowtype;d date:=(now() at time zone 'Africa/Lagos')::date;y integer;can_finance boolean;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'MFA required';end if;
 can_finance:=nimena_v2.honorary_staff(actor,'finance') or nimena_v2.honorary_staff(actor,'auditor');
 select * into m from nimena_v2.register where user_id=actor;
 if not found and not can_finance then raise exception 'Active test member or authorized Finance access required';end if;
 select * into p from nimena_v2.subscription_policies order by version desc limit 1;
 y:=extract(year from d)::integer-case when extract(month from d)<7 then 1 else 0 end;
 return jsonb_build_object('policy_version',p.version,'policy_enabled',p.enabled,'source_note',p.source_note,'period_start',make_date(y,7,1),'period_end',make_date(y+1,6,30),'next_renewal',make_date(y+1,7,1),'cutoff',make_date(y+1,p.half_month,p.half_day),
 'rates',coalesce((select jsonb_agg(jsonb_build_object('grade',r.grade,'annual_kobo',r.annual_kobo,'exempt',r.exempt) order by r.grade) from nimena_v2.subscription_rates r where r.policy_id=p.id),'[]'::jsonb),
 'own_quote',case when m.user_id is not null and m.effective_date<=d then nimena_v2.subscription_quote(p.id,m.grade,m.effective_date,y) else null end,
 'finance_quotes',case when can_finance then coalesce((select jsonb_agg(jsonb_build_object('membership_number',x.membership_number,'quote',nimena_v2.subscription_quote(p.id,x.grade,x.effective_date,y)) order by x.membership_number) from (select membership_number,grade,effective_date from nimena_v2.register where effective_date<=d order by membership_number limit 200) x),'[]'::jsonb) else '[]'::jsonb end,'finance_access',can_finance);
end $$;
create function public.v2_subscription_workspace() returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.subscription_workspace() $$;
revoke all on function nimena_v2.subscription_workspace(),public.v2_subscription_workspace() from public,anon,authenticated;
grant execute on function nimena_v2.subscription_workspace(),public.v2_subscription_workspace() to authenticated;
notify pgrst,'reload schema';
