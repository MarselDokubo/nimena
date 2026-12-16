-- Controlled sandbox only. Requires 013. Never activates live tariff collection.
begin;
create table nimena_v3_config.payment_test_attempts(
 reference text primary key check(reference~'^NIMV3TEST-[a-f0-9]{32}$'),
 case_id uuid not null,case_revision integer not null,charge_code text not null,
 payer_id uuid not null references auth.users(id),payer_email text not null,
 amount_minor bigint not null check(amount_minor>0),currency text not null check(currency='NGN'),
 state text not null default 'initializing' check(state in ('initializing','ready','init_unknown','verified','failed','abandoned','reversed')),
 checkout_url text,provider_id text unique,paid_at timestamptz,created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
 foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create unique index v3_test_one_active_fee on nimena_v3_config.payment_test_attempts(case_id,case_revision,charge_code)
 where state in ('initializing','ready','init_unknown','verified');
alter table nimena_v3_config.payment_test_attempts enable row level security;
revoke all on nimena_v3_config.payment_test_attempts from public,anon,authenticated,service_role;
create function nimena_v3_config.payment_test_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c nimena_v3_config.intake_cases%rowtype; a nimena_v3_config.payment_test_attempts%rowtype; t nimena_v3_config.monetary_catalogue%rowtype; d jsonb; em text;
begin
 if op not in ('payment_test_reserve','payment_test_status','detail') then return nimena_v3_config.institutional_dispatch(op,p);end if;
 d:=nimena_v3_config.institutional_dispatch('detail',jsonb_build_object('case_id',p->>'case_id'));
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if c.owner_id is distinct from u or c.grade not in ('student','graduate','associate') or c.state<>'test_ready' or d->>'correction_active'='true' then
 if op='detail' then return d;end if;raise exception 'Current owned standard application required';end if;
 select * into t from nimena_v3_config.monetary_catalogue where rule_version=c.rule_version and basis=c.grade
 and charge_code=case c.grade when 'student' then 'A004' when 'graduate' then 'A003' when 'associate' then 'A005' end and currency='NGN' and amount_kind='fixed' and amount_minor>0;
 if not found then if op='detail' then return d;end if;raise exception 'Tariff unavailable';end if;
 select * into a from nimena_v3_config.payment_test_attempts where case_id=c.id and case_revision=c.revision and charge_code=t.charge_code order by created_at desc,reference desc limit 1;
 if op='detail' then return d||jsonb_build_object('payment_test',jsonb_build_object('charge_code',t.charge_code,'amount_minor',t.amount_minor,'currency',t.currency,'state',coalesce(a.state,'not_started'),'reference',a.reference));end if;
 if (p->>'revision')::int is distinct from c.revision then raise exception 'Stale application';end if;
 if op='payment_test_status' then if a.reference is null or p->>'reference' is distinct from a.reference then raise exception 'Payment unavailable';end if;return to_jsonb(a);end if;
 if a.state in ('initializing','ready','init_unknown','verified') then return to_jsonb(a)||jsonb_build_object('fresh',false);end if;
 select lower(email) into em from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false);
 if em is null then raise exception 'Verified payer required';end if;
 insert into nimena_v3_config.payment_test_attempts(reference,case_id,case_revision,charge_code,payer_id,payer_email,amount_minor,currency)
 values('NIMV3TEST-'||replace(gen_random_uuid()::text,'-',''),c.id,c.revision,t.charge_code,u,em,t.amount_minor,t.currency) returning * into a;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'payment_test_reserved',c.id);
 return to_jsonb(a)||jsonb_build_object('fresh',true);
end$$;
create function nimena_v3_config.payment_test_finish(p_reference text,p_url text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if p_url is not null and p_url!~'^https://checkout[.]paystack[.]com/[A-Za-z0-9_-]+$' then return false;end if;
 update nimena_v3_config.payment_test_attempts set state=case when p_url is null then 'init_unknown' else 'ready' end,checkout_url=p_url,updated_at=now()
 where reference=p_reference and state='initializing';return found;
end$$;
create function nimena_v3_config.payment_test_record(p_reference text,p_provider_id text,p_amount bigint,p_currency text,p_domain text,p_status text,p_email text,p_paid_at timestamptz)
returns boolean language plpgsql security definer set search_path='' as $$
declare a nimena_v3_config.payment_test_attempts%rowtype; c nimena_v3_config.intake_cases%rowtype;
begin
 if p_domain is distinct from 'test' or p_status is null or p_status not in ('success','reversed','failed','abandoned') or p_provider_id is null or p_provider_id!~'^[0-9]+$' then return false;end if;
 select * into a from nimena_v3_config.payment_test_attempts where reference=p_reference;if not found then return false;end if;
 select * into c from nimena_v3_config.intake_cases where id=a.case_id for update;
 select * into a from nimena_v3_config.payment_test_attempts where reference=p_reference for update;
 if p_amount is distinct from a.amount_minor or p_currency is distinct from a.currency or lower(p_email) is distinct from a.payer_email or (a.provider_id is not null and a.provider_id<>p_provider_id) then return false;end if;
 if p_status='success' and (p_paid_at is null or a.state in ('failed','abandoned','reversed')) then return false;end if;
 if a.state='verified' and p_status not in ('success','reversed') then return false;end if;
 update nimena_v3_config.payment_test_attempts set provider_id=p_provider_id,state=case when p_status='success' then 'verified' else p_status end,paid_at=coalesce(paid_at,p_paid_at),updated_at=now() where reference=p_reference;
 -- Test payment is retained independently from the live initial-payment clearance table.
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(a.payer_id,'payment_test_'||p_status,a.case_id);
 return true;
end$$;
create function public.v3_payment_test_finish(p_reference text,p_url text) returns boolean language sql security invoker set search_path='' as $$select nimena_v3_config.payment_test_finish(p_reference,p_url)$$;
create function public.v3_payment_test_record(p_reference text,p_provider_id text,p_amount bigint,p_currency text,p_domain text,p_status text,p_email text,p_paid_at timestamptz) returns boolean language sql security invoker set search_path='' as $$select nimena_v3_config.payment_test_record(p_reference,p_provider_id,p_amount,p_currency,p_domain,p_status,p_email,p_paid_at)$$;
revoke all on function nimena_v3_config.payment_test_dispatch(text,jsonb),nimena_v3_config.payment_test_finish(text,text),nimena_v3_config.payment_test_record(text,text,bigint,text,text,text,text,timestamptz),public.v3_payment_test_finish(text,text),public.v3_payment_test_record(text,text,bigint,text,text,text,text,timestamptz) from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.payment_test_finish(text,text),nimena_v3_config.payment_test_record(text,text,bigint,text,text,text,text,timestamptz),public.v3_payment_test_finish(text,text),public.v3_payment_test_record(text,text,bigint,text,text,text,text,timestamptz) to service_role;
-- This gate is for the controlled preview only. No live payment or standing is established.
create function nimena_v3_config.payment_test_clear(p_case uuid) returns boolean language sql stable set search_path='' as $$
select coalesce((select case when c.grade='honorary' then true else
 exists(select 1 from nimena_v3_config.payment_test_attempts a join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code=a.charge_code and t.basis=c.grade
 where a.case_id=c.id and a.case_revision=c.revision and a.payer_id=c.owner_id and a.state='verified'
 and a.provider_id is not null and a.paid_at is not null and a.amount_minor=t.amount_minor and a.currency=t.currency
 and t.charge_code=case c.grade when 'student' then 'A004' when 'graduate' then 'A003' when 'associate' then 'A005' end)
 end from nimena_v3_config.intake_cases c where c.id=p_case and c.state='test_ready' and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing'))),false);
$$;
revoke all on function nimena_v3_config.payment_test_clear(uuid) from public,anon,authenticated,service_role;
create or replace function nimena_v3_config.institutional_gates(p_case uuid) returns jsonb language plpgsql stable set search_path='' as $$
declare c nimena_v3_config.intake_cases%rowtype; pol nimena_v3_config.institutional_policy%rowtype; docs boolean:=false; merits boolean:=false; finance_ok boolean;
begin
 select * into c from nimena_v3_config.intake_cases where id=p_case;if not found then return '{}'::jsonb;end if;
 select * into pol from nimena_v3_config.institutional_policy where rule_version=c.rule_version and route_code=c.route_code and enabled;
 finance_ok:=c.grade='honorary' or exists(select 1 from nimena_v3_config.initial_payment_clearances pay
 join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code=pay.charge_code and t.basis=c.grade
 where pay.case_id=c.id and pay.case_revision=c.revision and pay.revoked_at is null and t.enabled and t.actual_commencement_on<=current_date
 and t.charge_code in ('A001','A002','A003','A004','A005') and t.amount_minor=pay.amount_minor and t.currency=pay.currency);
 if pol.enabled then
 docs:=not exists(select 1 from unnest(pol.evidence_criteria) k(criterion) where not exists(
 select 1 from nimena_v3_config.evidence_items e join lateral
 (select f.status,f.details from nimena_v3_config.evidence_findings f where f.evidence_id=e.id order by f.recorded_at desc,f.id desc limit 1) v on true
 where e.case_id=c.id and e.case_revision=c.revision and e.criterion=k.criterion and v.status='verified_accepted'
 and v.details @> '{"authenticity":"confirmed","validity":"confirmed","level_relevance":"satisfied","acceptance":"accepted"}'
 and (not(e.metadata?'storage_object_id') or e.metadata->>'scan_state'='clean')));
 merits:=not exists(select 1 from unnest(pol.professional_criteria) k(criterion) where not exists(
 select 1 from (select f.* from nimena_v3_config.professional_findings f where f.case_id=c.id and f.case_revision=c.revision and f.criterion=k.criterion order by f.recorded_at desc,f.id desc limit 1) f
 join nimena_v3_config.evidence_items e on e.id=f.evidence_id and e.case_id=c.id and e.case_revision=c.revision
 join lateral (select v.id,v.status from nimena_v3_config.evidence_findings v where v.evidence_id=e.id order by v.recorded_at desc,v.id desc limit 1) v on true
 where f.finding='M' and v.id=f.verification_id and v.status='verified_accepted'));
 end if;
 return jsonb_build_object('policy',coalesce(pol.enabled,false),'initial_finance',nimena_v3_config.payment_test_clear(c.id),'actual_fee_clearance',finance_ok,'evidence',docs,'professional',merits,
 'sponsorship_or_nomination',case when c.grade='honorary' then nimena_v3_config.nomination_clear(c.id) else nimena_v3_config.professional_sponsorship_clear(c.id) end,
 'cm3_independent',c.route_code<>'CM3','revision_current',c.state='test_ready' and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing')));
end$$;

CREATE OR REPLACE FUNCTION nimena_v3_config.shared_dispatch(op text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); actor_role text;
begin
 select a.role into actor_role from nimena_v3_config.actors a where a.user_id=u and a.enabled;
 if u is null or actor_role is null then raise exception 'Approved V3 test actor required' using errcode='42501';end if;
 if exists(select 1 from nimena_v3_config.dual_test_identities d where d.user_id=u) then
  if not exists(select 1 from nimena_v3_config.dual_test_identities d where d.user_id=u and d.allowed_role=actor_role)
  or not exists(select 1 from nimena_v2.test_access t where t.user_id=u and t.enabled)
  then raise exception 'Dual test authorization unavailable' using errcode='42501';end if;
 elsif exists(select 1 from public.user_roles r where r.user_id=u and r.revoked_at is null)
 or exists(select 1 from nimena_v2.test_access t where t.user_id=u)
 or exists(select 1 from nimena_v2.appointments a where a.user_id=u)
 then raise exception 'Dedicated V3 test actor required' using errcode='42501';end if;
 return nimena_v3_config.payment_test_dispatch(op,p);
end$function$;
commit;
