-- Staged preview upgrade, requires 009–012. No office appointments, payments or clearances are fabricated.
begin;
alter table nimena_v3_config.actors drop constraint actors_role_check,
 add constraint actors_role_check check(role in ('applicant','nominator','reviewer','benefactor','sponsor','officer'));
alter table nimena_v3_config.dual_test_identities drop constraint dual_test_identities_allowed_role_check,
 add constraint dual_test_identities_allowed_role_check check(allowed_role in ('applicant','nominator','reviewer','benefactor','sponsor','officer'));
create table nimena_v3_config.institutional_assignments(
 case_id uuid references nimena_v3_config.intake_cases(id),user_id uuid references auth.users(id),
 office text check(office in ('secretariat','committee','board','committee_chair','board_chair','national_chair','council','council_chair','finance')),
 authority text not null check(length(btrim(authority))>2),enabled boolean not null default true,primary key(case_id,user_id,office));
create table nimena_v3_config.institutional_policy(
 rule_version text,route_code text,authority text not null check(length(btrim(authority))>2),
 evidence_criteria text[] not null check(cardinality(evidence_criteria)>0),professional_criteria text[] not null check(cardinality(professional_criteria)>0),
 enabled boolean not null default false,primary key(rule_version,route_code));
-- Only a trusted future provider integration may insert verified payment records.
create table nimena_v3_config.initial_payment_clearances(
 case_id uuid,case_revision integer,provider_reference text not null unique,charge_code text not null,
 amount_minor bigint not null check(amount_minor>0),currency text not null check(currency='NGN'),verified_at timestamptz not null,revoked_at timestamptz,
 primary key(case_id,case_revision),foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create table nimena_v3_config.institutional_events(
 id uuid primary key default gen_random_uuid(),case_id uuid not null,case_revision integer not null,seq integer not null,
 actor_id uuid not null references auth.users(id),office text not null,action text not null,from_stage text not null,to_stage text not null,
 record jsonb not null,created_at timestamptz not null default now(),unique(case_id,case_revision,seq),
 foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create table nimena_v3_config.nomination_verifications(
 id uuid primary key default gen_random_uuid(),case_id uuid not null,case_revision integer not null,actor_id uuid not null references auth.users(id),
 record jsonb not null,created_at timestamptz not null default now(),unique(case_id,case_revision),
 foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create table nimena_v3_config.final_lists(
 id uuid primary key default gen_random_uuid(),case_id uuid not null,case_revision integer not null,
 council_event uuid not null unique references nimena_v3_config.institutional_events(id),content jsonb not null,locked_by uuid not null references auth.users(id),
 locked_at timestamptz not null default now(),unique(case_id,case_revision),foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
do $$declare t text;begin foreach t in array array['institutional_assignments','institutional_policy','initial_payment_clearances','institutional_events','nomination_verifications','final_lists'] loop
 execute format('alter table nimena_v3_config.%I enable row level security',t);execute format('revoke all on nimena_v3_config.%I from public,anon,authenticated,service_role',t);end loop;end$$;
create function nimena_v3_config.office_current(p_user uuid,p_office text) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v2.appointments a join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled
 join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 join nimena_v3_config.actors x on x.user_id=u.id and x.enabled and x.role in ('officer','reviewer','nominator')
 join nimena_v3_config.dual_test_identities d on d.user_id=u.id and d.allowed_role=x.role
 where a.user_id=p_user and a.office=p_office and a.authority='V2 controlled test appointment only; no institutional authority'
 and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and (u.banned_until is null or u.banned_until<now()));
$$;
create function nimena_v3_config.institutional_can(p_case uuid,p_user uuid,p_office text) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.institutional_assignments a join nimena_v3_config.intake_cases c on c.id=a.case_id
 where a.case_id=p_case and a.user_id=p_user and a.office=p_office and a.enabled and c.owner_id<>p_user and nimena_v3_config.office_current(p_user,p_office)
 and not exists(select 1 from nimena_v3_config.professional_endorsements e where e.case_id=c.id and e.case_revision=c.revision and e.sponsor_id=p_user));
$$;
create function nimena_v3_config.institutional_stage(p_case uuid,p_revision integer) returns text language sql stable set search_path='' as $$
select coalesce((select e.to_stage from nimena_v3_config.institutional_events e where e.case_id=p_case and e.case_revision=p_revision order by e.seq desc limit 1),'screening');
$$;
create function nimena_v3_config.nomination_clear(p_case uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.intake_cases c join nimena_v3_config.nomination_verifications v on v.case_id=c.id and v.case_revision=c.revision
 where c.id=p_case and c.grade='honorary' and c.route_code='council' and c.state='test_ready'
 and v.record @> '{"nonmember_checked":true,"package_checked":true,"collective_motion_checked":true,"conflict_free":true}'::jsonb
 and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing')));
$$;
create function nimena_v3_config.institutional_gates(p_case uuid) returns jsonb language plpgsql stable set search_path='' as $$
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
 return jsonb_build_object('policy',coalesce(pol.enabled,false),'initial_finance',finance_ok,'evidence',docs,'professional',merits,
 'sponsorship_or_nomination',case when c.grade='honorary' then nimena_v3_config.nomination_clear(c.id) else nimena_v3_config.professional_sponsorship_clear(c.id) end,
 'cm3_independent',c.route_code<>'CM3','revision_current',c.state='test_ready' and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing')));
end$$;
create function nimena_v3_config.institutional_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); ar text; c nimena_v3_config.intake_cases%rowtype; cid uuid; stage text; body_name text; office_name text; action_name text; next_stage text; d jsonb; gates jsonb; rec jsonb; k text; last_record nimena_v3_config.institutional_events%rowtype; list_row nimena_v3_config.final_lists%rowtype; eid uuid;
begin
 select a.role into ar from nimena_v3_config.actors a join auth.users x on x.id=a.user_id and x.email_confirmed_at is not null and not coalesce(x.is_anonymous,false) and (x.banned_until is null or x.banned_until<now()) where a.user_id=u and a.enabled;
 if ar is null then raise exception 'Verified actor required';end if;
 if op='catalog' then
 if ar='officer' then return jsonb_build_object('role',ar);end if;
 d:=nimena_v3_config.professional_sponsor_dispatch(op,p);
 if ar='reviewer' then d:=jsonb_set(d,'{forms}',(select coalesce(jsonb_agg(to_jsonb(f)),'[]') from nimena_v3_config.form_profiles f where exists(select 1 from nimena_v3_config.reviewer_offices o where o.user_id=u and o.enabled and o.body=f.review_body)));end if;return d;
 end if;
 if op='institutional_queue' then
 if ar not in ('officer','reviewer') or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Officer MFA required';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('case_id',q.id,'grade',q.grade,'route',q.route_code,'revision',q.revision,'office',a.office,'stage',nimena_v3_config.institutional_stage(q.id,q.revision)) order by q.created_at desc)
 from nimena_v3_config.institutional_assignments a join nimena_v3_config.intake_cases q on q.id=a.case_id where a.user_id=u and q.state='test_ready' and nimena_v3_config.institutional_can(q.id,u,a.office)),'[]');
 end if;
 if op='create' and p->>'grade'='honorary' and p->>'route'='council' and (ar<>'nominator' or auth.jwt()->>'aal' is distinct from 'aal2' or not(nimena_v3_config.office_current(u,'secretariat') or nimena_v3_config.office_current(u,'council'))) then raise exception 'Authorised Council nomination entry required';end if;
 if op in ('create','respond','sponsor_queue') then return nimena_v3_config.professional_sponsor_dispatch(op,p);end if;
 if ar='officer' and op not in ('institutional_detail','institutional_action') then raise exception 'Officer operation unavailable';end if;
 cid:=(p->>'case_id')::uuid;select * into c from nimena_v3_config.intake_cases where id=cid for update;if not found then raise exception 'Case unavailable';end if;
 stage:=nimena_v3_config.institutional_stage(cid,c.revision);gates:=nimena_v3_config.institutional_gates(cid);
 select f.review_body into body_name from nimena_v3_config.form_profiles f where f.grade=c.grade and f.rule_version=c.rule_version;
 if op='detail' then
 d:=nimena_v3_config.professional_sponsor_dispatch(op,p);
 return d||jsonb_build_object('institutional',jsonb_build_object('stage',stage,'gates',gates),'nomination_clear',nimena_v3_config.nomination_clear(cid));end if;
 if op in ('professional_finding','cm3') then
 if stage<>'review' or not gates @> '{"initial_finance":true,"sponsorship_or_nomination":true,"revision_current":true}'::jsonb then raise exception 'Screening, payment and endorsement gates required';end if;
 if c.grade='honorary' then return nimena_v3_config.correction_dispatch(op,p);end if;end if;
 if op in ('evidence_review','portfolio_add','evidence_add','request_correction') and stage not in ('screening','review') then raise exception 'Locked assessment; authorised return required';end if;
 if op not in ('institutional_detail','institutional_action') then return nimena_v3_config.professional_sponsor_dispatch(op,p);end if;
 office_name:=p->>'office';
 if ar not in ('officer','reviewer') or auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v3_config.institutional_can(cid,u,office_name) then raise exception 'Assigned independent office required';end if;
 select * into last_record from nimena_v3_config.institutional_events where case_id=cid and case_revision=c.revision order by seq desc limit 1;
 select * into list_row from nimena_v3_config.final_lists where case_id=cid and case_revision=c.revision;
 if op='institutional_detail' then
 return jsonb_build_object('case_id',cid,'revision',c.revision,'grade',c.grade,'route',c.route_code,'stage',stage,'office',office_name,'body',body_name,'gates',gates,
 'last_event',last_record.id,'final_list',case when list_row.id is not null then to_jsonb(list_row)-'locked_by' else null end,
 'events',(select coalesce(jsonb_agg(to_jsonb(e)-'actor_id' order by e.seq),'[]') from nimena_v3_config.institutional_events e where e.case_id=cid and e.case_revision=c.revision),
 'nomination',(select to_jsonb(v)-'actor_id' from nimena_v3_config.nomination_verifications v where v.case_id=cid and v.case_revision=c.revision),
 'name',case when c.grade='honorary' then c.payload->>'nominee' else c.payload->>'name' end,
 'motion',case when c.grade='honorary' and c.route_code='council' then c.payload->>'motion' else null end,'resolution',case when c.grade='honorary' and c.route_code='council' then c.payload->>'resolution' else null end);
 end if;
 if (p->>'revision')::int is distinct from c.revision or p->>'last_event' is distinct from coalesce(last_record.id::text,'') or not gates @> '{"revision_current":true}'::jsonb or p->>'conflict_free' is distinct from 'yes' then raise exception 'Stale packet or conflict';end if;
 action_name:=p->>'action';rec:=p->'record';
 if jsonb_typeof(rec) is distinct from 'object' or octet_length(rec::text)>30000 then raise exception 'Invalid record';end if;
 foreach k in array array['reason','authority_reference'] loop if length(btrim(coalesce(rec->>k,''))) not between 3 and 2000 then raise exception 'Reason and authority required';end if;end loop;
 if action_name='verify_nomination' then
 if c.grade<>'honorary' or c.route_code<>'council' or stage<>'screening' or office_name<>'secretariat' or not rec @> '{"nonmember_checked":true,"package_checked":true,"collective_motion_checked":true,"conflict_free":true}'::jsonb then raise exception 'Independent Council nomination verification required';end if;
 foreach k in array array['register_reference','identity_reference','contribution_reference','motion_reference'] loop if length(btrim(coalesce(rec->>k,''))) not between 3 and 2000 then raise exception 'Independent verification reference required';end if;end loop;
 insert into nimena_v3_config.nomination_verifications(case_id,case_revision,actor_id,record) values(cid,c.revision,u,rec) returning id into eid;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,action_name,eid);return jsonb_build_object('id',eid);
 end if;
 if office_name is distinct from (case stage when 'screening' then 'secretariat' when 'review' then body_name when 'chair' then body_name||'_chair' when 'national' then 'national_chair' when 'council' then 'council' when 'final_list' then 'council_chair' else null end) then raise exception 'Wrong office or stage';end if;
 if exists(select 1 from nimena_v3_config.institutional_events e where e.case_id=cid and e.case_revision=c.revision and e.actor_id=u and e.office<>office_name and e.action not in ('return','defer')) then raise exception 'Separate independent officer required';end if;
 if action_name='return' and stage in ('chair','national','council') then next_stage:='review';
 elsif action_name='defer' and stage in ('screening','review','chair','national','council') then next_stage:='deferred';
 elsif stage='screening' and action_name='screen' then
 if not gates @> '{"policy":true,"initial_finance":true,"sponsorship_or_nomination":true,"evidence":true}'::jsonb then raise exception 'Screening prerequisites incomplete';end if;next_stage:='review';
 elsif stage='review' and action_name='recommend' then next_stage:='chair';
 elsif stage='chair' and action_name='approve' then next_stage:='national';
 elsif stage='national' and action_name='approve' then next_stage:='council';
 elsif stage='council' and action_name in ('approve','decline') then next_stage:=case action_name when 'approve' then 'final_list' else 'declined' end;
 elsif stage='final_list' and action_name='approve_list' then
 if list_row.id is null or p->>'list_id' is distinct from list_row.id::text or last_record.id is distinct from list_row.council_event then raise exception 'Exact locked list required';end if;
 rec:=rec||jsonb_build_object('list_id',list_row.id,'exact_contents',list_row.content);next_stage:='conditions';
 else raise exception 'Action unavailable';end if;
 if action_name='recommend' or (stage='council' and action_name in ('approve','decline')) then
 if not rec @> '{"collective_record":true,"quorum_confirmed":true}'::jsonb or length(btrim(coalesce(rec->>'meeting_reference',''))) not between 3 and 2000 or length(btrim(coalesce(rec->>'quorum_reference',''))) not between 3 and 2000 then raise exception 'Collective governance record required';end if;end if;
 if next_stage in ('chair','national','council','final_list','conditions') and not gates @> '{"policy":true,"initial_finance":true,"sponsorship_or_nomination":true,"evidence":true,"professional":true,"cm3_independent":true}'::jsonb then raise exception 'Prior gate incomplete';end if;
 insert into nimena_v3_config.institutional_events(case_id,case_revision,seq,actor_id,office,action,from_stage,to_stage,record)
 values(cid,c.revision,coalesce(last_record.seq,0)+1,u,office_name,action_name,stage,next_stage,rec||jsonb_build_object('prior_event',last_record.id,'grade',c.grade,'route',c.route_code,'rule_version',c.rule_version,'conflict_free',true,'test_only',true,'gates',gates)) returning id into eid;
 if next_stage='final_list' then
 insert into nimena_v3_config.final_lists(case_id,case_revision,council_event,content,locked_by)
 values(cid,c.revision,eid,jsonb_build_object('version',1,'cases',jsonb_build_array(jsonb_build_object('case_id',cid,'revision',c.revision,'name',case when c.grade='honorary' then c.payload->>'nominee' else c.payload->>'name' end,'grade',c.grade,'route',c.route_code,'council_event',eid,'council_reference',rec->>'meeting_reference','conditions',rec->>'conditions'))),u);end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'institutional_'||action_name,eid);return jsonb_build_object('id',eid,'stage',next_stage);
end$$;
revoke all on function nimena_v3_config.office_current(uuid,text),nimena_v3_config.institutional_can(uuid,uuid,text),nimena_v3_config.institutional_stage(uuid,integer),nimena_v3_config.nomination_clear(uuid),nimena_v3_config.institutional_gates(uuid),nimena_v3_config.institutional_dispatch(text,jsonb) from public,anon,authenticated,service_role;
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
 return nimena_v3_config.institutional_dispatch(op,p);
end$function$;
commit;
