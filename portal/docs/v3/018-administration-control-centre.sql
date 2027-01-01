-- Staged administrative workspace. No account grants, real tariffs, decisions or member data changed.
begin;
alter table nimena_v3_config.actors drop constraint actors_role_check,
 add constraint actors_role_check check(role in ('applicant','nominator','reviewer','benefactor','sponsor','officer','admin','auditor'));
alter table nimena_v3_config.dual_test_identities drop constraint dual_test_identities_allowed_role_check,
 add constraint dual_test_identities_allowed_role_check check(allowed_role in ('applicant','nominator','reviewer','benefactor','sponsor','officer','admin','auditor'));
create table nimena_v3_config.directory_holds(
 person_id uuid primary key references nimena_v2.directory(person_id),active boolean not null,
 updated_by uuid not null references auth.users(id),reason text not null,authority text not null,updated_at timestamptz not null default now());
create table nimena_v3_config.admin_events(
 id uuid primary key default gen_random_uuid(),actor_id uuid not null references auth.users(id),
 action text not null,object_id uuid,reason text not null,authority text not null,
 before_record jsonb,after_record jsonb,recorded_at timestamptz not null default now());
create table nimena_v3_config.configuration_requests(
 id uuid primary key default gen_random_uuid(),kind text not null check(kind in ('appointment','tariff','directory_verification','register_correction','criterion_matrix')),
 target text not null check(length(target) between 1 and 200),request_text text not null check(length(request_text) between 3 and 4000),
 authority text not null,requested_by uuid not null references auth.users(id),recorded_at timestamptz not null default now());
do $$declare t text;begin foreach t in array array['directory_holds','admin_events','configuration_requests'] loop
 execute format('alter table nimena_v3_config.%I enable row level security',t);
 execute format('revoke all on nimena_v3_config.%I from public,anon,authenticated,service_role',t);end loop;end$$;
create or replace function nimena_v3_config.professional_sponsor_eligible(p_case uuid,p_person uuid,p_new boolean)
returns boolean language sql stable set search_path='' as $$
select exists(
 select 1 from nimena_v3_config.intake_cases c
 join nimena_v2.directory d on d.person_id=p_person
 join nimena_v3_config.actors a on a.user_id=d.user_id and a.enabled and a.role='sponsor'
 join nimena_v3_config.dual_test_identities x on x.user_id=d.user_id and x.allowed_role='sponsor'
 join nimena_v2.test_access t on t.user_id=d.user_id and t.enabled
 join auth.users u on u.id=d.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 and (u.banned_until is null or u.banned_until<now())
 where c.id=p_case and c.grade in ('corporate','fellow') and d.user_id<>c.owner_id
 and not exists(select 1 from nimena_v3_config.directory_holds h where h.person_id=d.person_id and h.active)
 and (not p_new or d.available) and d.financial_valid_until>now()
 and coalesce(length(btrim(d.verification_reference)),0)>0 and coalesce(length(btrim(d.membership_number)),0)>0
 and exists(select 1 from public.user_roles r where r.user_id=d.user_id and r.role='member' and r.revoked_at is null)
 and case when c.grade='corporate' then d.grade='corporate'
 else d.fellowship_source='NIMENA' and d.fellowship_verified_until>now() end);
$$;

create function nimena_v3_config.admin_access(p_user uuid,p_role text) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.actors a
 join nimena_v3_config.dual_test_identities d on d.user_id=a.user_id and d.allowed_role=a.role
 join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled
 join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 where a.user_id=p_user and a.enabled and a.role=p_role and (u.banned_until is null or u.banned_until<now())
 and case p_role when 'admin' then exists(select 1 from public.user_roles r where r.user_id=a.user_id and r.role='system_admin' and r.revoked_at is null)
 when 'auditor' then exists(select 1 from nimena_v2.appointments x where x.user_id=a.user_id and x.office='auditor' and x.revoked_at is null and x.starts_at<=now() and (x.ends_at is null or x.ends_at>now())) else false end);
$$;
create function nimena_v3_config.admin_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();ar text;cid uuid;target_id uuid;office_name text;reason text;authority text;flag boolean;
 c nimena_v3_config.intake_cases%rowtype;old_value jsonb;new_value jsonb;eid uuid;kind text;target text;request_text text;body_name text;
 section_name text;page_no integer;search_text text;
begin
 select a.role into ar from nimena_v3_config.actors a where a.user_id=u and a.enabled;
 if ar is null then raise exception 'Actor required';end if;
 if ar not in ('admin','auditor') then
 if op like 'admin_%' then raise exception 'Administrative access denied' using errcode='42501';end if;
 return nimena_v3_config.certificate_dispatch(op,p);end if;
 if not nimena_v3_config.admin_access(u,ar) then raise exception 'Current administrative appointment required' using errcode='42501';end if;
 if op='catalog' then return jsonb_build_object('role',ar);end if;
 if auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Administration MFA required' using errcode='42501';end if;
 if op='admin_overview' then
 return jsonb_build_object('role',ar,
 'cases',(select count(*) from nimena_v3_config.intake_cases),
 'submitted',(select count(*) from nimena_v3_config.intake_cases where state='test_ready'),
 'members',(select count(*) from nimena_v3_config.test_register r where nimena_v3_config.test_register_current(r.case_id)),
 'pending_corrections',(select count(*) from nimena_v3_config.correction_requests where state in ('requested','editing')),
 'payments',(select count(*) from nimena_v3_config.payment_test_attempts),
 'verified_minor',(select coalesce(sum(amount_minor),0) from nimena_v3_config.payment_test_attempts where state='verified' and currency='NGN'),
 'active_tariffs',(select count(*) from nimena_v3_config.monetary_catalogue where enabled and actual_commencement_on<=current_date),
 'certificate_drafts',(select count(*) from nimena_v3_config.test_certificate_drafts),
 'grade_stages',(select coalesce(jsonb_agg(to_jsonb(x)),'[]') from (select grade,case when state='draft' then 'draft' else nimena_v3_config.institutional_stage(id,revision) end as stage,count(*) from nimena_v3_config.intake_cases group by 1,2 order by 1,2) x),
 'payment_states',(select coalesce(jsonb_agg(to_jsonb(x)),'[]') from (select state,count(*),sum(amount_minor) as amount_minor from nimena_v3_config.payment_test_attempts group by state order by state) x),
 'evidence_states',(select coalesce(jsonb_agg(to_jsonb(x)),'[]') from (select coalesce(metadata->>'scan_state','reference_only') as state,count(*) from nimena_v3_config.evidence_items group by 1 order by 1) x),
 'benefactor_states',(select coalesce(jsonb_agg(to_jsonb(x)),'[]') from (select state,count(*) from nimena_v3_config.benefactor_requests group by state order by state) x));
 end if;
 if op='admin_list' then
 section_name:=p->>'section';page_no:=least(1000,greatest(0,coalesce((p->>'page')::integer,0)));search_text:=left(btrim(coalesce(p->>'search','')),150);
 if section_name='applications' then return coalesce((select jsonb_agg(to_jsonb(x)) from (select c.id,c.grade,c.route_code,c.revision,c.state,nimena_v3_config.institutional_stage(c.id,c.revision) as stage,c.updated_at,
 coalesce(c.payload->>'name',c.payload->>'nominee','') as name from nimena_v3_config.intake_cases c
 where search_text='' or strpos(lower(concat_ws(' ',c.id::text,c.grade,c.route_code,c.payload->>'name',c.payload->>'nominee')),lower(search_text))>0
 order by c.updated_at desc,c.id limit 50 offset page_no*50) x),'[]');
 elsif section_name='appointments' then return coalesce((select jsonb_agg(to_jsonb(x)) from (select a.user_id,u2.email,a.office,a.authority,a.starts_at,a.ends_at,a.revoked_at,x.role,
 nimena_v3_config.office_current(a.user_id,a.office) as assignable from nimena_v2.appointments a join auth.users u2 on u2.id=a.user_id left join nimena_v3_config.actors x on x.user_id=a.user_id
 where search_text='' or strpos(lower(concat_ws(' ',u2.email,a.office)),lower(search_text))>0 order by a.office,a.user_id limit 50 offset page_no*50) x),'[]');
 elsif section_name='directory' then return coalesce((select jsonb_agg(to_jsonb(x)) from (select d.person_id,d.display_name,d.membership_number,d.grade,d.available,d.financial_valid_until,d.fellowship_source,d.fellowship_verified_until,coalesce(h.active,false) as held
 from nimena_v2.directory d left join nimena_v3_config.directory_holds h on h.person_id=d.person_id
 where search_text='' or strpos(lower(concat_ws(' ',d.display_name,d.membership_number,d.grade)),lower(search_text))>0 order by d.display_name,d.person_id limit 50 offset page_no*50) x),'[]');
 elsif section_name='tariffs' then return coalesce((select jsonb_agg(to_jsonb(x)) from (select charge_code,basis,purpose,amount_minor,currency,amount_kind,charging_condition,approved_authority,actual_commencement_on,enabled
 from nimena_v3_config.monetary_catalogue where search_text='' or strpos(lower(concat_ws(' ',charge_code,basis,purpose)),lower(search_text))>0 order by charge_code,basis,rule_version limit 50 offset page_no*50) x),'[]');
 elsif section_name='payments' then return coalesce((select jsonb_agg(to_jsonb(x)) from (select reference,case_id,case_revision,charge_code,amount_minor,currency,state,provider_id,paid_at,updated_at
 from nimena_v3_config.payment_test_attempts where search_text='' or strpos(lower(concat_ws(' ',reference,case_id::text,charge_code,state)),lower(search_text))>0 order by created_at desc,reference limit 50 offset page_no*50) x),'[]');
 elsif section_name='register' then return coalesce((select jsonb_agg(to_jsonb(x)) from (select r.case_id,r.membership_number,r.name,r.grade,r.effective_date,r.activated_at,case when nimena_v3_config.test_register_current(r.case_id) then 'active_test' else 'on_hold' end as status
 from nimena_v3_config.test_register r where search_text='' or strpos(lower(concat_ws(' ',r.membership_number,r.name,r.grade)),lower(search_text))>0 order by r.activated_at desc,r.id limit 50 offset page_no*50) x),'[]');
 elsif section_name='audit' then return coalesce((select jsonb_agg(to_jsonb(x)) from (select id,actor_id,action,object_id,recorded_at from nimena_v3_config.audit
 where search_text='' or strpos(lower(concat_ws(' ',action,object_id::text,actor_id::text)),lower(search_text))>0 order by id desc limit 50 offset page_no*50) x),'[]');
 elsif section_name='changes' then return coalesce((select jsonb_agg(to_jsonb(x)) from (select id,actor_id,action,object_id,reason,authority,before_record,after_record,recorded_at from nimena_v3_config.admin_events
 where search_text='' or strpos(lower(concat_ws(' ',action,object_id::text)),lower(search_text))>0 order by recorded_at desc,id desc limit 50 offset page_no*50) x),'[]');
 elsif section_name='requests' then return coalesce((select jsonb_agg(to_jsonb(x)) from (select id,kind,target,request_text,authority,requested_by,recorded_at from nimena_v3_config.configuration_requests
 where search_text='' or strpos(lower(concat_ws(' ',kind,target)),lower(search_text))>0 order by recorded_at desc,id desc limit 50 offset page_no*50) x),'[]');
 else raise exception 'Unknown report';end if;
 end if;
 if op='admin_case' then
 cid:=(p->>'case_id')::uuid;select * into c from nimena_v3_config.intake_cases where id=cid;if not found then raise exception 'Case unavailable';end if;
 select review_body into body_name from nimena_v3_config.form_profiles where grade=c.grade and rule_version=c.rule_version;
 return jsonb_build_object('case_id',c.id,'revision',c.revision,'grade',c.grade,'route',c.route_code,'state',c.state,'name',coalesce(c.payload->>'name',c.payload->>'nominee',''),
 'stage',nimena_v3_config.institutional_stage(c.id,c.revision),'gates',nimena_v3_config.institutional_gates(c.id),
 'assignments',(select coalesce(jsonb_agg(jsonb_build_object('user_id',a.user_id,'email',x.email,'office',a.office,'enabled',a.enabled,'authority',a.authority)),'[]') from nimena_v3_config.institutional_assignments a join auth.users x on x.id=a.user_id where a.case_id=c.id),
 'eligible',(select coalesce(jsonb_agg(jsonb_build_object('user_id',a.user_id,'email',x.email,'office',a.office)),'[]') from nimena_v2.appointments a join auth.users x on x.id=a.user_id join nimena_v3_config.actors act on act.user_id=a.user_id
 where a.user_id<>c.owner_id and a.user_id<>u and act.role in ('reviewer','officer') and a.office in ('secretariat',body_name,body_name||'_chair','national_chair','council','council_chair','finance')
 and nimena_v3_config.office_current(a.user_id,a.office) and (a.office<>body_name or (act.role='reviewer' and exists(select 1 from nimena_v3_config.reviewer_offices ro where ro.user_id=a.user_id and ro.body=body_name and ro.enabled)))
 and not exists(select 1 from nimena_v3_config.professional_endorsements e where e.case_id=c.id and e.case_revision=c.revision and e.sponsor_id=a.user_id)),
 'history',(select coalesce(jsonb_agg(to_jsonb(e)-'record' order by e.seq),'[]') from nimena_v3_config.institutional_events e where e.case_id=c.id and e.case_revision=c.revision));
 end if;
 if ar<>'admin' then raise exception 'Read-only auditor' using errcode='42501';end if;
 reason:=btrim(coalesce(p->>'reason',''));authority:=btrim(coalesce(p->>'authority',''));
 if length(reason) not between 3 and 2000 or length(authority) not between 3 and 2000 then raise exception 'Reason and authority required';end if;
 if op='admin_assignment' then
 cid:=(p->>'case_id')::uuid;target_id:=(p->>'user_id')::uuid;office_name:=p->>'office';
 if jsonb_typeof(p->'enabled') is distinct from 'boolean' then raise exception 'Explicit assignment state required';end if;flag:=(p->>'enabled')::boolean;
 select * into c from nimena_v3_config.intake_cases where id=cid for update;
 if not found or c.owner_id=target_id or target_id=u or (p->>'revision')::int is distinct from c.revision or c.state<>'test_ready' then raise exception 'Current independent case assignment required';end if;
 select review_body into body_name from nimena_v3_config.form_profiles where grade=c.grade and rule_version=c.rule_version;
 if body_name is null or body_name not in ('committee','board') or office_name is null or office_name not in ('secretariat',body_name,body_name||'_chair','national_chair','council','council_chair','finance') then raise exception 'Inapplicable office';end if;
 select to_jsonb(a) into old_value from nimena_v3_config.institutional_assignments a where a.case_id=cid and a.user_id=target_id and a.office=office_name;
 if flag then
 if not nimena_v3_config.office_current(target_id,office_name) or not exists(select 1 from nimena_v3_config.actors a where a.user_id=target_id and a.enabled and a.role in ('reviewer','officer'))
 or exists(select 1 from nimena_v3_config.professional_endorsements e where e.case_id=cid and e.case_revision=c.revision and e.sponsor_id=target_id)
 or (office_name=body_name and not exists(select 1 from nimena_v3_config.reviewer_offices ro join nimena_v3_config.actors act on act.user_id=ro.user_id and act.role='reviewer' where ro.user_id=target_id and ro.body=body_name and ro.enabled)) then raise exception 'Current verified appointment required';end if;
 insert into nimena_v3_config.institutional_assignments(case_id,user_id,office,authority,enabled) values(cid,target_id,office_name,authority,true)
 on conflict(case_id,user_id,office) do update set enabled=true,authority=excluded.authority;
 else
 if old_value is null then raise exception 'Assignment unavailable';end if;
 update nimena_v3_config.institutional_assignments set enabled=false where case_id=cid and user_id=target_id and office=office_name;
 end if;
 if office_name=body_name then
 insert into nimena_v3_config.reviewer_assignments(case_id,reviewer_id,enabled) values(cid,target_id,flag)
 on conflict(case_id,reviewer_id) do update set enabled=excluded.enabled;end if;
 select to_jsonb(a) into new_value from nimena_v3_config.institutional_assignments a where a.case_id=cid and a.user_id=target_id and a.office=office_name;
 elsif op='admin_directory_hold' then
 target_id:=(p->>'person_id')::uuid;
 if jsonb_typeof(p->'enabled') is distinct from 'boolean' then raise exception 'Explicit hold state required';end if;flag:=(p->>'enabled')::boolean;
 perform 1 from nimena_v2.directory where person_id=target_id for update;if not found then raise exception 'Directory record unavailable';end if;
 select to_jsonb(h) into old_value from nimena_v3_config.directory_holds h where h.person_id=target_id;
 insert into nimena_v3_config.directory_holds(person_id,active,updated_by,reason,authority) values(target_id,flag,u,reason,authority)
 on conflict(person_id) do update set active=excluded.active,updated_by=u,reason=excluded.reason,authority=excluded.authority,updated_at=now();
 select to_jsonb(h) into new_value from nimena_v3_config.directory_holds h where h.person_id=target_id;cid:=target_id;
 elsif op='admin_configuration_request' then
 kind:=p->>'kind';target:=btrim(coalesce(p->>'target',''));request_text:=btrim(coalesce(p->>'request_text',''));
 if kind is null or kind not in ('appointment','tariff','directory_verification','register_correction','criterion_matrix') or length(target) not between 1 and 200 or length(request_text) not between 3 and 4000 then raise exception 'Valid configuration request required';end if;
 insert into nimena_v3_config.configuration_requests(kind,target,request_text,authority,requested_by) values(kind,target,request_text,authority,u) returning id into cid;
 new_value:=jsonb_build_object('kind',kind,'target',target,'status','recorded_not_applied');
 else raise exception 'Administrative operation not permitted';end if;
 insert into nimena_v3_config.admin_events(actor_id,action,object_id,reason,authority,before_record,after_record) values(u,op,cid,reason,authority,old_value,new_value) returning id into eid;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,cid);
 return jsonb_build_object('id',eid);
end$$;
revoke all on function nimena_v3_config.admin_access(uuid,text),nimena_v3_config.admin_dispatch(text,jsonb) from public,anon,authenticated,service_role;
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
 return nimena_v3_config.admin_dispatch(op,p);
end$function$;
commit;
