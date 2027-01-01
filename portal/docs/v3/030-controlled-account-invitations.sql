-- 030: controlled invitation only. No real office or member status is granted.
begin;
create table nimena_v3_config.controlled_test_offices(
 user_id uuid not null references auth.users(id),office text not null check(office in ('admin','auditor','secretariat','committee','board','committee_chair','board_chair','national_chair','council','council_chair','finance')),
 authority text not null,starts_at timestamptz not null default now(),ends_at timestamptz not null,revoked_at timestamptz,primary key(user_id,office));
create table nimena_v3_config.account_invitations(
 id uuid primary key default gen_random_uuid(),email text not null check(email=lower(btrim(email)) and length(email)<=254),role text not null check(role in ('applicant','benefactor','reviewer','officer','auditor')),
 office text,token_hash text not null unique check(token_hash~'^[a-f0-9]{64}$'),issued_by uuid not null references auth.users(id),authority text not null,
 created_at timestamptz not null default now(),expires_at timestamptz not null default now()+interval '7 days',consumed_at timestamptz,consumed_by uuid references auth.users(id),revoked_at timestamptz,
 check(((role in ('applicant','benefactor') and office is null) or (role='reviewer' and office in ('committee','board')) or (role='officer' and office in ('secretariat','committee_chair','board_chair','national_chair','council','council_chair','finance')) or (role='auditor' and office='auditor')) is true));
alter table nimena_v3_config.controlled_test_offices enable row level security;
alter table nimena_v3_config.account_invitations enable row level security;
revoke all on nimena_v3_config.controlled_test_offices,nimena_v3_config.account_invitations from public,anon,authenticated,service_role;
create view nimena_v3_config.test_appointment_directory with (security_invoker=true) as
 select user_id,office,authority,starts_at,ends_at,revoked_at from nimena_v2.appointments
 union all select user_id,office,authority,starts_at,ends_at,revoked_at from nimena_v3_config.controlled_test_offices;
revoke all on nimena_v3_config.test_appointment_directory from public,anon,authenticated,service_role;
create or replace function nimena_v3_config.admin_access(p_user uuid,p_role text) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.controlled_test_offices o join nimena_v3_config.actors a on a.user_id=o.user_id and a.enabled and a.role=p_role join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now()) where o.user_id=p_user and o.office=p_role and o.revoked_at is null and o.ends_at>now()) or exists(select 1 from nimena_v3_config.actors a
 join nimena_v3_config.dual_test_identities d on d.user_id=a.user_id and d.allowed_role=a.role
 join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled
 join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 where a.user_id=p_user and a.enabled and a.role=p_role and (u.banned_until is null or u.banned_until<now())
 and case p_role when 'admin' then exists(select 1 from public.user_roles r where r.user_id=a.user_id and r.role='system_admin' and r.revoked_at is null)
 when 'auditor' then exists(select 1 from nimena_v2.appointments x where x.user_id=a.user_id and x.office='auditor' and x.revoked_at is null and x.starts_at<=now() and (x.ends_at is null or x.ends_at>now())) else false end);
$$;

create or replace function nimena_v3_config.office_current(p_user uuid,p_office text) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.controlled_test_offices o join nimena_v3_config.actors a on a.user_id=o.user_id and a.enabled and a.role in ('officer','reviewer') join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now()) where o.user_id=p_user and o.office=p_office and o.revoked_at is null and o.ends_at>now()) or exists(select 1 from nimena_v2.appointments a join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled
 join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 join nimena_v3_config.actors x on x.user_id=u.id and x.enabled and x.role in ('officer','reviewer','nominator')
 join nimena_v3_config.dual_test_identities d on d.user_id=u.id and d.allowed_role=x.role
 where a.user_id=p_user and a.office=p_office and a.authority='V2 controlled test appointment only; no institutional authority'
 and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and (u.banned_until is null or u.banned_until<now()));
$$;

create or replace function nimena_v3_config.admin_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
 nimena_v3_config.office_current(a.user_id,a.office) as assignable from nimena_v3_config.test_appointment_directory a join auth.users u2 on u2.id=a.user_id left join nimena_v3_config.actors x on x.user_id=a.user_id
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
 'eligible',(select coalesce(jsonb_agg(jsonb_build_object('user_id',a.user_id,'email',x.email,'office',a.office)),'[]') from nimena_v3_config.test_appointment_directory a join auth.users x on x.id=a.user_id join nimena_v3_config.actors act on act.user_id=a.user_id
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

create function nimena_v3_config.invitation_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();e text;r text;o text;h text;why text;v uuid;
begin
 if op not in ('account_invite_list','account_invite_create','account_invite_revoke','account_test_disable') then return nimena_v3_config.certificate_artifact_dispatch(op,p);end if;
 if not nimena_v3_config.admin_access(u,'admin') or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Current test administrator with MFA required';end if;
 if op='account_invite_list' then return coalesce((select jsonb_agg(to_jsonb(x)-'token_hash' order by x.created_at desc) from (select * from nimena_v3_config.account_invitations order by created_at desc limit 100) x),'[]');end if;
 if op='account_test_disable' then
 why:=btrim(coalesce(p->>'authority',''));
 if length(why) not between 3 and 2000 then raise exception 'Revocation reason required';end if;
 select consumed_by into v from nimena_v3_config.account_invitations where id=(p->>'id')::uuid and consumed_by is not null for update;
 if v is null or v=u then raise exception 'Invited account unavailable';end if;
 update nimena_v3_config.actors set enabled=false where user_id=v and role<>'admin';
 if not found then raise exception 'Invited account unavailable';end if;
 update nimena_v3_config.controlled_test_offices set revoked_at=coalesce(revoked_at,now()) where user_id=v;
 update nimena_v3_config.reviewer_offices set enabled=false where user_id=v;
 insert into nimena_v3_config.admin_events(actor_id,action,object_id,reason,authority) values(u,op,v,why,'Controlled test account revocation');
 elsif op='account_invite_revoke' then
 update nimena_v3_config.account_invitations set revoked_at=now() where id=(p->>'id')::uuid and consumed_at is null and revoked_at is null returning id into v;
 if v is null then raise exception 'Invitation unavailable';end if;
 else
 e:=lower(btrim(coalesce(p->>'email','')));r:=p->>'role';o:=nullif(p->>'office','');h:=p->>'token_hash';why:=btrim(coalesce(p->>'authority',''));
 if e!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or length(e)>254 or length(why) not between 3 and 2000 or coalesce(h,'')!~'^[a-f0-9]{64}$' or coalesce(r,'') not in ('applicant','benefactor','reviewer','officer','auditor') then raise exception 'Invalid test invitation';end if;
 perform pg_advisory_xact_lock(hashtextextended(e,0));
 if exists(select 1 from auth.users x where lower(x.email)=e) then raise exception 'Existing account requires independent authorised role review';end if;
 update nimena_v3_config.account_invitations set revoked_at=now() where email=e and consumed_at is null and revoked_at is null;
 insert into nimena_v3_config.account_invitations(email,role,office,token_hash,issued_by,authority) values(e,r,o,h,u,why) returning id into v;
 end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,v);
 return jsonb_build_object('id',v);
end$$;
create function nimena_v3_config.invite_check(p_hash text,p_email text) returns boolean language sql security definer stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.account_invitations i where i.token_hash=p_hash and i.email=lower(btrim(p_email)) and i.consumed_at is null and i.revoked_at is null and i.expires_at>now() and nimena_v3_config.admin_access(i.issued_by,'admin'));
$$;
create function nimena_v3_config.invite_claim(p_hash text) returns boolean language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();x auth.users%rowtype;i nimena_v3_config.account_invitations%rowtype;
begin
 if u is null then return false;end if;
 select * into x from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false) and (banned_until is null or banned_until<now()) for update;
 if not found then return false;end if;
 select * into i from nimena_v3_config.account_invitations where token_hash=p_hash and email=lower(x.email) for update;
 if not found or i.revoked_at is not null or i.consumed_at is not null or i.expires_at<=now() or x.created_at<i.created_at or not nimena_v3_config.admin_access(i.issued_by,'admin') then return false;end if;
 if exists(select 1 from nimena_v3_config.actors where user_id=u) or exists(select 1 from nimena_v2.test_access where user_id=u) or exists(select 1 from nimena_v2.appointments where user_id=u) or exists(select 1 from public.user_roles where user_id=u and revoked_at is null and role<>'applicant') then return false;end if;
 -- The shared auth trigger grants every new account a default V2 applicant role. Remove it only for this new, invitation-bound identity.
 update public.user_roles set revoked_at=now() where user_id=u and role='applicant' and revoked_at is null;
 insert into nimena_v3_config.actors(user_id,role,enabled) values(u,i.role,true);
 insert into nimena_v3_config.registration_consents(user_id,privacy_version) values(u,'test-2026-12-10');
 if i.office is not null then insert into nimena_v3_config.controlled_test_offices(user_id,office,authority,ends_at) values(u,i.office,'Controlled V3 test only: '||i.authority,now()+interval '90 days');end if;
 if i.role='reviewer' then insert into nimena_v3_config.reviewer_offices(user_id,body,enabled) values(u,i.office,true);end if;
 update nimena_v3_config.account_invitations set consumed_at=now(),consumed_by=u where id=i.id;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'controlled_invite_activated',i.id);
 return true;
end$$;
create function public.v3_invite_check(p_hash text,p_email text) returns boolean language sql security invoker set search_path='' as $$select nimena_v3_config.invite_check(p_hash,p_email)$$;
create function public.v3_invite_claim(p_hash text) returns boolean language sql security invoker set search_path='' as $$select nimena_v3_config.invite_claim(p_hash)$$;
revoke all on function nimena_v3_config.invitation_dispatch(text,jsonb),nimena_v3_config.invite_check(text,text),nimena_v3_config.invite_claim(text),public.v3_invite_check(text,text),public.v3_invite_claim(text) from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.invite_check(text,text),public.v3_invite_check(text,text) to anon,authenticated;
grant execute on function nimena_v3_config.invite_claim(text),public.v3_invite_claim(text) to authenticated;
-- Prevent self-service registration from granting V3 access even if an obsolete UI flag is turned on.
update nimena_v3_config.registration_policy set enabled=false;
revoke execute on function public.v3_enroll_confirmed_signup(text),nimena_v3_config.enroll_confirmed_signup(text) from authenticated;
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
 if exists(select 1 from nimena_v3_config.controlled_test_offices o where o.user_id=u) and not exists(select 1 from nimena_v3_config.controlled_test_offices o where o.user_id=u and o.revoked_at is null and o.ends_at>now()) then raise exception 'Controlled test appointment expired or revoked' using errcode='42501';end if;
 return nimena_v3_config.invitation_dispatch(op,p);
end$function$;
commit;
