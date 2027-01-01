-- Staged 016. Only the controlled test register, never V2 or official membership.
begin;
create table nimena_v3_config.test_finance_reconciliations(
 id uuid primary key default gen_random_uuid(),case_id uuid not null,case_revision integer not null,
 list_id uuid not null references nimena_v3_config.final_lists(id),actor_id uuid not null references auth.users(id),
 payments jsonb not null,authority_reference text not null,reason text not null,recorded_at timestamptz not null default now(),
 foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create table nimena_v3_config.test_register(
 id uuid primary key default gen_random_uuid(),case_id uuid not null unique,case_revision integer not null,
 user_id uuid not null unique references auth.users(id),membership_number text not null unique check(membership_number~'^TEST-V3-[A-F0-9]{16}$'),
 name text not null,grade text not null check(grade in ('student','graduate','associate')),
 effective_date date not null,list_id uuid not null references nimena_v3_config.final_lists(id),
 finance_id uuid not null references nimena_v3_config.test_finance_reconciliations(id),
 activated_by uuid not null references auth.users(id),conditions jsonb not null,
 activated_at timestamptz not null default now(),foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
do $$declare t text;begin foreach t in array array['test_finance_reconciliations','test_register'] loop
 execute format('alter table nimena_v3_config.%I enable row level security',t);
 execute format('revoke all on nimena_v3_config.%I from public,anon,authenticated,service_role',t);end loop;end$$;
create function nimena_v3_config.test_payment_packet(p_case uuid) returns jsonb language sql stable set search_path='' as $$
select coalesce(jsonb_agg(jsonb_build_object('charge_code',f.charge_code,'purpose',f.purpose,'amount_minor',f.amount_minor,'currency',f.currency,
 'reference',a.reference,'provider_id',a.provider_id,'paid_at',a.paid_at,'verified',a.reference is not null) order by f.charge_code),'[]')
 from nimena_v3_config.test_fee_options(p_case) f
 join nimena_v3_config.intake_cases c on c.id=p_case
 left join lateral (select x.reference,x.provider_id,x.paid_at from nimena_v3_config.payment_test_attempts x
 where x.case_id=c.id and x.case_revision=c.revision and x.charge_code=f.charge_code and x.state='verified'
 and x.amount_minor=f.amount_minor and x.currency=f.currency and x.payer_id=c.owner_id and x.provider_id is not null and x.paid_at is not null limit 1) a on true;
$$;
create function nimena_v3_config.test_finance_current(p_case uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.intake_cases c
 join nimena_v3_config.final_lists l on l.case_id=c.id and l.case_revision=c.revision
 join nimena_v3_config.test_finance_reconciliations f on f.id=(select x.id from nimena_v3_config.test_finance_reconciliations x where x.case_id=c.id and x.case_revision=c.revision order by x.recorded_at desc,x.id desc limit 1)
 where c.id=p_case and f.list_id=l.id and f.payments=nimena_v3_config.test_payment_packet(c.id)
 and jsonb_array_length(f.payments)=3 and not exists(select 1 from jsonb_array_elements(f.payments) z where z->>'verified' is distinct from 'true')
 and nimena_v3_config.test_final_list_clear(c.id));
$$;
create function nimena_v3_config.test_register_current(p_case uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.test_register r join nimena_v3_config.intake_cases c on c.id=r.case_id and c.revision=r.case_revision
 where r.case_id=p_case and nimena_v3_config.institutional_stage(c.id,c.revision)='active_test' and nimena_v3_config.test_finance_current(c.id)
 and exists(select 1 from nimena_v3_config.test_finance_reconciliations f where f.id=r.finance_id and f.payments=nimena_v3_config.test_payment_packet(c.id)));
$$;
create function nimena_v3_config.post_approval_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();c nimena_v3_config.intake_cases%rowtype; l nimena_v3_config.final_lists%rowtype; f nimena_v3_config.test_finance_reconciliations%rowtype;r nimena_v3_config.test_register%rowtype;
 d jsonb;packet jsonb;stage text;office_name text;action_name text;rec jsonb;last_record nimena_v3_config.institutional_events%rowtype; eid uuid; eff date;member_name text;
begin
 if op not in ('detail','institutional_detail','institutional_action') then return nimena_v3_config.payment_test_dispatch(op,p);end if;
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if not found then raise exception 'Case unavailable';end if;
 stage:=nimena_v3_config.institutional_stage(c.id,c.revision);office_name:=p->>'office';action_name:=p->>'action';
 if op='institutional_action' and action_name not in ('reconcile_test_fees','activate_test_member') then return nimena_v3_config.payment_test_dispatch(op,p);end if;
 if op in ('detail','institutional_detail') then d:=nimena_v3_config.payment_test_dispatch(op,p);end if;
 if c.grade not in ('student','graduate','associate') or stage not in ('conditions','active_test') then
 if op='institutional_action' then raise exception 'Post-approval action unavailable';end if;return d;end if;
 if op='detail' and c.owner_id is distinct from u then return d;end if;
 select * into l from nimena_v3_config.final_lists where case_id=c.id and case_revision=c.revision;
 select * into f from nimena_v3_config.test_finance_reconciliations where case_id=c.id and case_revision=c.revision order by recorded_at desc,id desc limit 1;
 select * into r from nimena_v3_config.test_register where case_id=c.id and case_revision=c.revision;
 packet:=nimena_v3_config.test_payment_packet(c.id);
 if op in ('detail','institutional_detail') then
 return d||jsonb_build_object('post_approval',jsonb_build_object('payments',packet,'final_list_clear',nimena_v3_config.test_final_list_clear(c.id),
 'finance_clear',nimena_v3_config.test_finance_current(c.id),'finance_reference',f.id,
 'conditions',l.content->'cases'->0->>'conditions',
 'member',case when r.id is not null then jsonb_build_object('id',r.id,'name',r.name,'membership_number',r.membership_number,'grade',r.grade,'effective_date',r.effective_date,'status',case when nimena_v3_config.test_register_current(c.id) then 'active_test' else 'on_hold' end) else null end));
 end if;
 if auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v3_config.institutional_can(c.id,u,office_name) or stage<>'conditions'
 or (p->>'revision')::int is distinct from c.revision or p->>'list_id' is distinct from l.id::text or p->>'conflict_free' is distinct from 'yes'
 or not nimena_v3_config.test_final_list_clear(c.id) then raise exception 'Current approved packet and independent assigned office required';end if;
 select * into last_record from nimena_v3_config.institutional_events where case_id=c.id and case_revision=c.revision order by seq desc limit 1;
 if p->>'last_event' is distinct from last_record.id::text then raise exception 'Stale decision packet';end if;
 rec:=p->'record';
 if jsonb_typeof(rec) is distinct from 'object' or octet_length(rec::text)>20000 or length(btrim(coalesce(rec->>'reason',''))) not between 3 and 2000 or length(btrim(coalesce(rec->>'authority_reference',''))) not between 3 and 2000 then raise exception 'Reason and authority required';end if;
 if action_name='reconcile_test_fees' then
 if office_name<>'finance' or not rec @> '{"sandbox_only":true,"payments_checked":true}'::jsonb or jsonb_array_length(packet)<>3 or exists(select 1 from jsonb_array_elements(packet) z where z->>'verified' is distinct from 'true') then raise exception 'All three provider-verified sandbox fees required';end if;
 if nimena_v3_config.test_finance_current(c.id) then return jsonb_build_object('id',f.id);end if;
 insert into nimena_v3_config.test_finance_reconciliations(case_id,case_revision,list_id,actor_id,payments,authority_reference,reason)
 values(c.id,c.revision,l.id,u,packet,rec->>'authority_reference',rec->>'reason') returning id into eid;
 elsif action_name='activate_test_member' then
 if office_name<>'secretariat' or f.actor_id is not distinct from u or not nimena_v3_config.test_finance_current(c.id)
 or not rec @> '{"sandbox_only":true,"conditions_checked":true,"new_member_checked":true}'::jsonb
 or p->>'finance_id' is distinct from f.id::text then raise exception 'Separate Finance reconciliation and new-member conditions required';end if;
 if exists(select 1 from nimena_v2.register m where m.user_id=c.owner_id) or exists(select 1 from public.user_roles x where x.user_id=c.owner_id and x.role='member' and x.revoked_at is null) or exists(select 1 from nimena_v3_config.test_register z where z.user_id=c.owner_id) then raise exception 'Existing membership requires approved progression workflow';end if;
 if coalesce(rec->>'effective_date','')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Effective date required';end if;
 eff:=(rec->>'effective_date')::date;if eff>current_date or eff<l.locked_at::date or eff<last_record.created_at::date then raise exception 'Invalid effective date';end if;
 if length(btrim(coalesce(rec->>'conditions_evidence',''))) not between 3 and 2000 then raise exception 'Conditions completion evidence required';end if;
 member_name:=btrim(coalesce(c.payload->>'name',''));if length(member_name) not between 2 and 200 then raise exception 'Approved member name required';end if;
 insert into nimena_v3_config.test_register(case_id,case_revision,user_id,membership_number,name,grade,effective_date,list_id,finance_id,activated_by,conditions)
 values(c.id,c.revision,c.owner_id,'TEST-V3-'||upper(substr(replace(c.id::text,'-',''),1,16)),member_name,c.grade,eff,l.id,f.id,u,
 jsonb_build_object('recorded_conditions',l.content->'cases'->0->>'conditions','completion_evidence',rec->>'conditions_evidence','authority_reference',rec->>'authority_reference','reason',rec->>'reason','verified_at',now())) returning id into eid;
 insert into nimena_v3_config.institutional_events(case_id,case_revision,seq,actor_id,office,action,from_stage,to_stage,record)
 values(c.id,c.revision,last_record.seq+1,u,office_name,action_name,stage,'active_test',rec||jsonb_build_object('register_id',eid,'finance_id',f.id,'list_id',l.id,'test_only',true));
 else raise exception 'Unknown post-approval action';end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,action_name,eid);
 return jsonb_build_object('id',eid);
end$$;
revoke all on function nimena_v3_config.test_payment_packet(uuid),nimena_v3_config.test_finance_current(uuid),nimena_v3_config.test_register_current(uuid),nimena_v3_config.post_approval_dispatch(text,jsonb) from public,anon,authenticated,service_role;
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
 return nimena_v3_config.post_approval_dispatch(op,p);
end$function$;
commit;
