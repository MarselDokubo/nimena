
-- Version-bound recognition and explicit account consent; controlled V2 only.
create table nimena_v2.recognition_records(
 id uuid primary key default gen_random_uuid(), case_id uuid not null, version integer not null,
 status text not null check(status in ('scheduled','invested')), event_date date not null,
 event_reference text not null check(length(btrim(event_reference)) between 3 and 500),
 note text not null check(length(btrim(note)) between 3 and 2000),
 recorded_by uuid not null references auth.users(id), recorded_at timestamptz not null default now(),
 foreign key(case_id,version) references nimena_v2.versions(case_id,version)
);
create table nimena_v2.honorary_account_requests(
 case_id uuid primary key, version integer not null, target_id uuid not null references auth.users(id),
 requested_by uuid not null references auth.users(id), identity_reference text not null,
 requested_at timestamptz not null default now(), accepted_at timestamptz,
 foreign key(case_id,version) references nimena_v2.versions(case_id,version)
);
alter table nimena_v2.recognition_records enable row level security;
alter table nimena_v2.honorary_account_requests enable row level security;
revoke all on nimena_v2.recognition_records,nimena_v2.honorary_account_requests from public,anon,authenticated;
create function nimena_v2.honorary_link_eligible(p_case uuid,p_user uuid) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from auth.users u join nimena_v2.test_access t on t.user_id=u.id and t.enabled join public.user_roles r on r.user_id=u.id and r.role='applicant' and r.revoked_at is null join nimena_v2.cases c on c.id=p_case where u.id=p_user and c.grade='honorary' and c.test_only and c.initiator_id<>u.id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())
 and not exists(select 1 from nimena_v2.directory d where d.user_id=u.id) and not exists(select 1 from nimena_v2.register m where m.user_id=u.id) and not exists(select 1 from public.user_roles ur where ur.user_id=u.id and ur.role<>'applicant' and ur.revoked_at is null) and not exists(select 1 from nimena_v2.appointments a where a.user_id=u.id and a.revoked_at is null) and not exists(select 1 from nimena_v2.cases x where x.id<>c.id and x.discarded_at is null and (x.applicant_id=u.id or x.initiator_id=u.id)) and not exists(select 1 from nimena_v2.events e where e.case_id=c.id and e.actor_id=u.id) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=u.id));
$$;
revoke all on function nimena_v2.honorary_link_eligible(uuid,uuid) from public,anon,authenticated;
create function nimena_v2.request_honorary_account(p_case uuid,p_version integer,p_email text,p_reference text,p_conflict_free boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; target uuid;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.grade<>'honorary' or c.stage<>'conditions' or c.version<>p_version or c.applicant_id is not null or not nimena_v2.can_review_case(c.id,c.version,'secretariat') or not nimena_v2.honorary_staff(actor,'secretariat') or p_conflict_free is distinct from true or length(btrim(coalesce(p_reference,''))) not between 3 and 500 then raise exception 'Independent assigned Secretariat and current approved nomination required';end if;
 perform nimena_v2.check_review_gates(c.id,c.version);
 if not nimena_v2.has_clearance(c.id,c.version,'final_list') then raise exception 'Final-list approval required';end if;
 select id into target from auth.users where lower(email)=lower(btrim(p_email));
 if target is null or target=actor or not nimena_v2.honorary_link_eligible(c.id,target) then raise exception 'Eligible enrolled nonmember nominee account required';end if;
 insert into nimena_v2.honorary_account_requests(case_id,version,target_id,requested_by,identity_reference) values(c.id,c.version,target,actor,btrim(p_reference)) on conflict(case_id) do update set target_id=excluded.target_id,version=excluded.version,requested_by=excluded.requested_by,identity_reference=excluded.identity_reference,requested_at=now(),accepted_at=null where nimena_v2.honorary_account_requests.accepted_at is null;
 if not found then raise exception 'Account consent already recorded';end if;
 insert into nimena_v2.operations_audit(actor_id,action,details) values(actor,'honorary_account_requested',jsonb_build_object('case_id',c.id,'version',c.version,'test_only',true));
 return true;
end $$;
create function nimena_v2.honorary_account_invitations() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor();
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'MFA required';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('case_id',c.id,'version',c.version,'reference',c.reference,'name',v.snapshot->>'full_name') order by r.requested_at) from nimena_v2.honorary_account_requests r join nimena_v2.cases c on c.id=r.case_id and c.version=r.version join nimena_v2.versions v on v.case_id=c.id and v.version=c.version where r.target_id=actor and r.accepted_at is null and r.requested_at>now()-interval '7 days' and c.stage='conditions' and c.applicant_id is null and nimena_v2.honorary_link_eligible(c.id,actor)),'[]'::jsonb);
end $$;
create function nimena_v2.accept_honorary_account(p_case uuid,p_version integer,p_consent boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; r nimena_v2.honorary_account_requests%rowtype;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' or p_consent is distinct from true then raise exception 'Explicit nominee consent and MFA required';end if;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.grade<>'honorary' or c.stage<>'conditions' or c.applicant_id is not null or not nimena_v2.honorary_link_eligible(c.id,actor) then raise exception 'Current eligible nomination required';end if;
 select * into r from nimena_v2.honorary_account_requests where case_id=c.id and version=c.version and target_id=actor and accepted_at is null and requested_at>now()-interval '7 days' for update;
 if not found or not nimena_v2.honorary_staff(r.requested_by,'secretariat') then raise exception 'Current independent invitation required';end if;
 perform nimena_v2.check_review_gates(c.id,c.version);
 if not nimena_v2.has_clearance(c.id,c.version,'final_list') then raise exception 'Final-list approval required';end if;
 update nimena_v2.cases set applicant_id=actor where id=c.id;
 update nimena_v2.honorary_account_requests set accepted_at=now() where case_id=c.id;
 insert into nimena_v2.operations_audit(actor_id,action,details) values(actor,'honorary_account_consent',jsonb_build_object('case_id',c.id,'version',c.version,'test_only',true));
 return true;
end $$;
create function nimena_v2.record_test_recognition(p_case uuid,p_version integer,p_status text,p_date date,p_reference text,p_note text,p_conflict_free boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; rid uuid;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.grade not in ('fellow','honorary') or c.stage<>'conditions' or c.version<>p_version or not nimena_v2.can_review_case(c.id,c.version,'secretariat') or not nimena_v2.honorary_staff(actor,'secretariat') or p_conflict_free is distinct from true then raise exception 'Assigned Secretariat recognition review required';end if;
 perform nimena_v2.check_review_gates(c.id,c.version);
 if not nimena_v2.has_clearance(c.id,c.version,'final_list') or not nimena_v2.has_clearance(c.id,c.version,'final_finance') then raise exception 'Approved list and separate finance clearance required';end if;
 if p_status is null or p_status not in ('scheduled','invested') or p_date is null or (p_status='scheduled' and p_date<current_date) or (p_status='invested' and p_date>current_date) or length(btrim(coalesce(p_reference,''))) not between 3 and 500 or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Valid recognition event and evidence reference required';end if;
 if nimena_v2.has_clearance(c.id,c.version,'recognition') then raise exception 'Completed recognition is locked';end if;
 insert into nimena_v2.recognition_records(case_id,version,status,event_date,event_reference,note,recorded_by) values(c.id,c.version,p_status,p_date,btrim(p_reference),btrim(p_note),actor) returning id into rid;
 if p_status='invested' then
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'recognition',actor,'Controlled investiture exercise only; no actual recognition',jsonb_build_object('controlled_test',true,'record_id',rid,'event_date',p_date::text,'reference',btrim(p_reference))) on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 end if;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'secretariat','test_recognition_'||p_status,'conditions','conditions',btrim(p_note),jsonb_build_object('record_id',rid,'test_only',true));
 return true;
end $$;

create function public.v2_request_honorary_account(p_case uuid,p_version integer,p_email text,p_reference text,p_conflict_free boolean) returns boolean language sql security invoker set search_path='' as $$ select nimena_v2.request_honorary_account(p_case,p_version,p_email,p_reference,p_conflict_free) $$;
revoke all on function nimena_v2.request_honorary_account(uuid,integer,text,text,boolean),public.v2_request_honorary_account(uuid,integer,text,text,boolean) from public,anon,authenticated;
grant execute on function nimena_v2.request_honorary_account(uuid,integer,text,text,boolean),public.v2_request_honorary_account(uuid,integer,text,text,boolean) to authenticated;
create function public.v2_honorary_account_invitations() returns jsonb language sql security invoker set search_path='' as $$ select nimena_v2.honorary_account_invitations() $$;
revoke all on function nimena_v2.honorary_account_invitations(),public.v2_honorary_account_invitations() from public,anon,authenticated;
grant execute on function nimena_v2.honorary_account_invitations(),public.v2_honorary_account_invitations() to authenticated;
create function public.v2_accept_honorary_account(p_case uuid,p_version integer,p_consent boolean) returns boolean language sql security invoker set search_path='' as $$ select nimena_v2.accept_honorary_account(p_case,p_version,p_consent) $$;
revoke all on function nimena_v2.accept_honorary_account(uuid,integer,boolean),public.v2_accept_honorary_account(uuid,integer,boolean) from public,anon,authenticated;
grant execute on function nimena_v2.accept_honorary_account(uuid,integer,boolean),public.v2_accept_honorary_account(uuid,integer,boolean) to authenticated;
create function public.v2_record_test_recognition(p_case uuid,p_version integer,p_status text,p_date date,p_reference text,p_note text,p_conflict_free boolean) returns boolean language sql security invoker set search_path='' as $$ select nimena_v2.record_test_recognition(p_case,p_version,p_status,p_date,p_reference,p_note,p_conflict_free) $$;
revoke all on function nimena_v2.record_test_recognition(uuid,integer,text,date,text,text,boolean),public.v2_record_test_recognition(uuid,integer,text,date,text,text,boolean) from public,anon,authenticated;
grant execute on function nimena_v2.record_test_recognition(uuid,integer,text,date,text,text,boolean),public.v2_record_test_recognition(uuid,integer,text,date,text,text,boolean) to authenticated;
CREATE OR REPLACE FUNCTION nimena_v2.record_test_council(p_case uuid, p_version integer, p_record jsonb, p_conflict_free boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; dt date; k text; outcome text; conditions text; n integer; f integer; against integer; abst integer; rec integer;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'council' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow','honorary') or not nimena_v2.can_review_case(p_case,p_version,'council') or p_conflict_free is distinct from true or not exists(select 1 from nimena_v2.appointments a where a.user_id=actor and a.office='council' and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now())) then raise exception 'Assigned Council controlled test review required';end if;
 if exists(select 1 from nimena_v2.events e where e.case_id=c.id and e.version=c.version and e.actor_id=actor and e.action in ('record_collective_test','recommend','approve')) then raise exception 'Separate Council recording officer required';end if;
 perform nimena_v2.check_review_gates(c.id,c.version);
 if jsonb_typeof(p_record) is distinct from 'object' or not p_record @> '{"quorum_confirmed":true,"participation_confirmed":true,"test_only_confirmed":true}'::jsonb then raise exception 'Collective Council test governance confirmations required';end if;
 foreach k in array array['meeting_reference','resolution_reference','evidence_reference','governance_reference','note'] loop
 if length(btrim(coalesce(p_record->>k,''))) not between 3 and (case when k='note' then 2000 else 300 end) then raise exception 'Missing Council record field: %',k;end if;
 end loop;
 dt:=(p_record->>'meeting_date')::date; if dt is null or dt>current_date then raise exception 'Invalid meeting date';end if;
 n:=(p_record->>'participants')::integer;f:=(p_record->>'votes_for')::integer;against:=(p_record->>'votes_against')::integer;abst:=(p_record->>'abstentions')::integer;rec:=(p_record->>'recusals')::integer;
 if n is null or f is null or against is null or abst is null or rec is null or n not between 2 and 10000 or least(f,against,abst,rec)<0 or f+against+abst+rec<>n or f=0 then raise exception 'Invalid Council participation record';end if;
 outcome:=p_record->>'outcome';conditions:=btrim(coalesce(p_record->>'conditions',''));
 if outcome is null or outcome not in ('approved','approved_with_conditions','deferred','clarification','declined') or length(conditions)>2000 or (outcome='approved_with_conditions' and length(conditions)<3) then raise exception 'Invalid Council outcome or conditions';end if;
 if c.grade='honorary' and outcome in ('approved','approved_with_conditions') and (length(btrim(coalesce(p_record->>'payer_reference',''))) not between 3 and 500 or length(btrim(coalesce(p_record->>'funding_reference',''))) not between 3 and 500) then raise exception 'Council payer and funding references required';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'council',actor,'Controlled Council meeting exercise only; no institutional authority',jsonb_build_object('controlled_test',true,'meeting_reference',btrim(p_record->>'meeting_reference'),'resolution_reference',btrim(p_record->>'resolution_reference'),'meeting_date',dt::text,'outcome',outcome,'conditions',conditions,'quorum_verified',true,'participation_verified',true,'conflicts_checked',true,'minutes_reference',p_record->>'evidence_reference','governance_reference',p_record->>'governance_reference','payer_reference',case when c.grade='honorary' then btrim(p_record->>'payer_reference') else null end,'funding_reference',case when c.grade='honorary' then btrim(p_record->>'funding_reference') else null end,'participants',n,'votes_for',f,'votes_against',against,'abstentions',abst,'recusals',rec))
 on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.record_council_decision(c.id,c.version,btrim(p_record->>'meeting_reference'),btrim(p_record->>'resolution_reference'),dt,outcome,conditions,p_record->>'note',true);
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.prepare_test_final_list(p_cases uuid[], p_conflict_free boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); cid uuid; c nimena_v2.cases%rowtype; d nimena_v2.council_decisions%rowtype; n uuid; content jsonb:='[]'::jsonb; name text;
begin
 if p_conflict_free is distinct from true or coalesce(cardinality(p_cases),0) not between 1 and 100 or cardinality(p_cases)<>(select count(distinct x) from unnest(p_cases) x) then raise exception 'Select unique cases and confirm no conflict';end if;
 perform nimena_v2.require_office('council');
 for cid in select x from unnest(p_cases) x order by x loop
 select * into c from nimena_v2.cases where id=cid for update;
 if not found or c.stage<>'final_list' or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow','honorary') or not nimena_v2.can_review_case(c.id,c.version,'council') then raise exception 'Current assigned Council-approved case required';end if;
 if exists(select 1 from nimena_v2.final_list_items where case_id=c.id and case_version=c.version) then raise exception 'Case already on final list';end if;
 perform nimena_v2.check_review_gates(c.id,c.version);
 select * into d from nimena_v2.council_decisions where case_id=c.id and version=c.version and outcome in ('approved','approved_with_conditions') and governance_evidence @> '{"controlled_test":true}'::jsonb order by recorded_at desc,id desc limit 1;
 if not found or not nimena_v2.has_clearance(c.id,c.version,'council') then raise exception 'Current controlled Council approval required';end if;
 select snapshot->>'full_name' into name from nimena_v2.versions where case_id=c.id and version=c.version;
 if nullif(btrim(name),'') is null then raise exception 'Applicant name required';end if;
 perform nimena_v2.assign_test_next_office(c.id,'final_list',actor);
 content:=content||jsonb_build_array(jsonb_build_object('case_id',c.id,'case_version',c.version,'decision_id',d.id,'grade',c.grade,'route',c.route,'name',name));
 end loop;
 -- A single current Chairman must have an assignment for every case in the list.
 if not exists(select 1 from nimena_v2.appointments a join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled where a.office='council_chair' and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and a.user_id<>actor and not exists(select 1 from unnest(p_cases) pc(case_id) where not exists(select 1 from nimena_v2.assignments s where s.case_id=pc.case_id and s.office='council_chair' and s.user_id=a.user_id and s.revoked_at is null))) then raise exception 'No common assigned Chairman in Council';end if;
 insert into nimena_v2.final_lists(reference,content) values('TEST-LIST-'||upper(replace(gen_random_uuid()::text,'-','')),content) returning id into n;
 insert into nimena_v2.final_list_items(list_id,case_id,case_version,decision_id,approved_grade,approved_route,applicant_name)
 select n,(x->>'case_id')::uuid,(x->>'case_version')::integer,(x->>'decision_id')::uuid,x->>'grade',x->>'route',x->>'name' from jsonb_array_elements(content) x;
 -- Council decision had already changed stage; create dedicated notification events for the newly prepared list.
 for cid in select x from unnest(p_cases) x order by x loop
 select * into strict c from nimena_v2.cases where id=cid;
 with ev as (insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'council','prepare_test_final_list','final_list','final_list','Controlled final list prepared for separate approval.',jsonb_build_object('list_id',n,'test_only',true)) returning id)
 insert into nimena_v2.outbox(event_id,recipient_id,kind) select ev.id,s.user_id,'action_required' from ev cross join nimena_v2.assignments s join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office join nimena_v2.test_access t on t.user_id=s.user_id and t.enabled where s.case_id=cid and s.office='council_chair' and s.revoked_at is null and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) on conflict do nothing;
 end loop;
 return n;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.check_review_gates(p_case uuid, p_version integer)
 RETURNS void
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare c nimena_v2.cases%rowtype; k text;
begin
 select * into c from nimena_v2.cases where id=p_case;
 if not found or c.version<>p_version then raise exception 'Current case version required'; end if;
 foreach k in array array['intake','initial_finance','screening','review_body'] loop
   if not nimena_v2.has_clearance(c.id,c.version,k) then raise exception 'Missing current clearance: %',k; end if;
 end loop;
 if not coalesce(nimena_v2.sponsorship_clear(c.id),false) then raise exception 'Sponsorship hold'; end if;
 if c.grade='honorary' and (not nimena_v2.has_clearance(c.id,c.version,'nomination') or not nimena_v2.honorary_document_gate(c.id,c.version)) then raise exception 'Nomination hold'; end if;
 if not (c.test_only and c.grade in ('student','graduate','associate','corporate','fellow') and nimena_v2.test_evidence_complete(c.id,c.version) and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='screening' and revoked_at is null and details @> '{"controlled_test":true,"document_review":true}'::jsonb) and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null and details @> '{"controlled_test":true,"collective_record":true}'::jsonb)) then
 if not exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version) or exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and (scan_state<>'clean' or verified_at is null or sha256 is null)) then raise exception 'Evidence verification incomplete'; end if;
 end if;
 if not exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and office='national_chair' and action='approve' and to_stage='council') then raise exception 'National Chairman approval missing'; end if;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.can_finance_case(p_case uuid, p_version integer)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce((auth.jwt()->>'aal')='aal2',false) and exists(
 select 1 from nimena_v2.cases c join nimena_v2.assignments s on s.case_id=c.id and s.office='finance' and s.user_id=auth.uid() and s.revoked_at is null
 join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now())
 join nimena_v2.test_access t on t.user_id=s.user_id and t.enabled join auth.users u on u.id=s.user_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())
 where c.id=p_case and c.version=p_version and c.test_only and c.stage in ('conditions','active') and c.discarded_at is null and c.grade in ('student','graduate','associate','corporate','fellow','honorary') and c.initiator_id<>s.user_id and c.applicant_id is distinct from s.user_id
 and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=s.user_id)
 );
$function$
;
CREATE OR REPLACE FUNCTION nimena_v2.confirm_test_finance(p_case uuid, p_version integer, p_no_real_payment boolean, p_note text, p_conflict_free boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'conditions' or c.version<>p_version or not nimena_v2.can_finance_case(p_case,p_version) or p_conflict_free is distinct from true or p_no_real_payment is distinct from true or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Assigned Finance controlled test and confirmation required';end if;
 if not nimena_v2.has_clearance(c.id,c.version,'final_list') or not exists(select 1 from nimena_v2.final_lists fl join nimena_v2.final_list_items i on i.list_id=fl.id where i.case_id=c.id and i.case_version=c.version and fl.approved_at is not null and fl.content_digest=encode(sha256(convert_to(fl.content::text,'UTF8')),'hex')) then raise exception 'Locked final list required';end if;
 if c.grade='honorary' and not exists(select 1 from nimena_v2.council_decisions d where d.case_id=c.id and d.version=c.version and d.outcome in ('approved','approved_with_conditions') and length(btrim(coalesce(d.governance_evidence->>'payer_reference','')))>=3 and length(btrim(coalesce(d.governance_evidence->>'funding_reference','')))>=3) then raise exception 'Council payer and funding arrangement required';end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and enabled) or exists(select 1 from nimena_v2.invoices where case_id=c.id) then raise exception 'Real tariff or invoice requires actual finance processing';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'final_finance',actor,'Controlled test only; not payment or tariff exemption',jsonb_build_object('controlled_test',true,'no_enabled_tariff',true,'note',btrim(p_note))) on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'finance','confirm_test_finance','conditions','conditions',btrim(p_note),jsonb_build_object('controlled_test',true,'no_real_payment',true));
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.activate_test_member(p_case uuid, p_version integer, p_date date, p_conditions_checked boolean, p_note text, p_conflict_free boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; cond text;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'conditions' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow','honorary') or not nimena_v2.can_review_case(p_case,p_version,'secretariat') or p_conflict_free is distinct from true or p_conditions_checked is distinct from true or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Assigned Secretariat controlled activation required';end if;
 if c.grade in ('fellow','honorary') and not exists(select 1 from nimena_v2.recognition_records r join nimena_v2.clearances g on g.case_id=r.case_id and g.version=r.version and g.kind='recognition' and g.revoked_at is null and g.details->>'record_id'=r.id::text where r.case_id=c.id and r.version=c.version and r.status='invested' and r.event_date<=p_date) then raise exception 'Completed recognition and applicable effective date required';end if;
 if c.grade='honorary' and not exists(select 1 from nimena_v2.honorary_account_requests r where r.case_id=c.id and r.version=c.version and r.target_id=c.applicant_id and r.accepted_at is not null) then raise exception 'Accepted nominee account link required';end if;
 if p_date is null or p_date>current_date then raise exception 'Effective date not reached';end if;
 if not nimena_v2.has_clearance(c.id,c.version,'final_list') or not nimena_v2.has_clearance(c.id,c.version,'final_finance') or not exists(select 1 from nimena_v2.clearances f where f.case_id=c.id and f.version=c.version and f.kind='final_finance' and f.verified_by<>actor and f.revoked_at is null and f.details @> '{"controlled_test":true,"no_enabled_tariff":true}'::jsonb) then raise exception 'Separate controlled Finance clearance required';end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and enabled) or exists(select 1 from nimena_v2.invoices where case_id=c.id) then raise exception 'Real tariff or invoice requires actual finance processing';end if;
 select conditions into cond from nimena_v2.council_decisions where case_id=c.id and version=c.version and outcome in ('approved','approved_with_conditions') order by recorded_at desc,id desc limit 1;
 if not found then raise exception 'Council decision required';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'conditions',actor,'Controlled test conditions only; no institutional authority',jsonb_build_object('controlled_test',true,'effective_date',p_date::text,'recorded_conditions',coalesce(cond,''),'note',btrim(p_note))) on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.activate(c.id,c.version,p_note,true);
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.review_detail(p_case uuid, p_version integer, p_office text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); result jsonb;
begin
 if p_office is null or not nimena_v2.can_review_case(p_case,p_version,p_office) then raise exception 'Authorized assigned reviewer with MFA required'; end if;
 select jsonb_build_object('id',c.id,'reference',c.reference,'grade',c.grade,'route',c.route,'stage',c.stage,'version',c.version,'submitted_at',v.submitted_at,'declaration',v.declaration,'email',u.email,'snapshot',v.snapshot,
 'evidence',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'category',e.category,'name',split_part(e.object_path,'/',4),'scan_state',e.scan_state,'verified_at',e.verified_at,'test_assessment',(select jsonb_build_object('outcome',a.outcome,'note',a.note,'assessed_at',a.assessed_at) from nimena_v2.test_document_assessments a where a.evidence_id=e.id)) order by e.category,e.id) from nimena_v2.evidence e where e.case_id=c.id and e.version=c.version),'[]'::jsonb),
 'collective_record',(select jsonb_build_object('meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'meeting_date',r.meeting_date,'evidence_reference',r.evidence_reference,'governance_reference',r.governance_reference,'participants',r.participants,'votes_for',r.votes_for,'votes_against',r.votes_against,'abstentions',r.abstentions,'recusals',r.recusals,'outcome',r.outcome,'conditions',r.conditions,'note',r.note,'recorded_at',r.recorded_at) from nimena_v2.collective_test_records r where r.case_id=c.id and r.version=c.version order by r.recorded_at desc,r.id desc limit 1),'council_record',(select jsonb_build_object('meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'meeting_date',r.meeting_date,'outcome',r.outcome,'conditions',r.conditions,'recorded_at',r.recorded_at) from nimena_v2.council_decisions r where r.case_id=c.id and r.version=c.version order by r.recorded_at desc,r.id desc limit 1),'final_list',(select jsonb_build_object('id',l.id,'reference',l.reference,'version',l.version,'approved_at',l.approved_at,'content_digest',l.content_digest,'items',(select jsonb_agg(jsonb_build_object('reference',cc.reference,'name',i.applicant_name,'grade',i.approved_grade,'route',i.approved_route,'resolution_reference',cd.resolution_reference,'conditions',cd.conditions) order by cc.reference) from nimena_v2.final_list_items i join nimena_v2.cases cc on cc.id=i.case_id join nimena_v2.council_decisions cd on cd.id=i.decision_id where i.list_id=l.id)) from nimena_v2.final_lists l join nimena_v2.final_list_items ii on ii.list_id=l.id where ii.case_id=c.id and ii.case_version=c.version and p_office in ('council','council_chair') and not exists(select 1 from nimena_v2.final_list_items i where i.list_id=l.id and not nimena_v2.can_review_case(i.case_id,i.case_version,p_office)) order by l.version desc limit 1),'recognition',(select jsonb_build_object('status',r.status,'event_date',r.event_date,'event_reference',r.event_reference,'note',r.note) from nimena_v2.recognition_records r where r.case_id=c.id and r.version=c.version order by r.recorded_at desc,r.id desc limit 1),'nominee_account_status',case when c.grade='honorary' then case when c.applicant_id is not null then 'accepted' when exists(select 1 from nimena_v2.honorary_account_requests r where r.case_id=c.id and r.version=c.version and r.accepted_at is null and r.requested_at>now()-interval '7 days') then 'awaiting_consent' else 'not_linked' end else null end,'test_finance_ready',exists(select 1 from nimena_v2.clearances f where f.case_id=c.id and f.version=c.version and f.kind='final_finance' and f.revoked_at is null and (f.valid_until is null or f.valid_until>now()) and f.details @> '{"controlled_test":true,"no_enabled_tariff":true}'::jsonb),'test_screening_ready',nimena_v2.test_evidence_complete(c.id,c.version),'history',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'office',x.office,'action',x.action,'stage',x.to_stage,'note',x.note,'created_at',x.created_at) order by x.id) from nimena_v2.events x where x.case_id=c.id),'[]'::jsonb)) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version left join auth.users u on u.id=c.applicant_id where c.id=p_case;
 return result;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.test_finance_detail(p_case uuid, p_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); result jsonb;
begin
 if not nimena_v2.can_finance_case(p_case,p_version) then raise exception 'Assigned Finance reviewer with MFA required';end if;
 select jsonb_build_object('id',c.id,'reference',c.reference,'grade',c.grade,'route',c.route,'stage',c.stage,'version',c.version,'name',v.snapshot->>'full_name','final_list_reference',(select fl.reference from nimena_v2.final_lists fl join nimena_v2.final_list_items i on i.list_id=fl.id where i.case_id=c.id and i.case_version=c.version and fl.approved_at is not null limit 1),'conditions',(select d.conditions from nimena_v2.council_decisions d where d.case_id=c.id and d.version=c.version order by d.recorded_at desc,d.id desc limit 1),
 'payer_reference',(select d.governance_evidence->>'payer_reference' from nimena_v2.council_decisions d where d.case_id=c.id and d.version=c.version order by d.recorded_at desc,d.id desc limit 1),'funding_reference',(select d.governance_evidence->>'funding_reference' from nimena_v2.council_decisions d where d.case_id=c.id and d.version=c.version order by d.recorded_at desc,d.id desc limit 1),'enabled_tariff',exists(select 1 from nimena_v2.tariffs t where t.grade=c.grade and t.enabled),'invoices',(select count(*) from nimena_v2.invoices i where i.case_id=c.id),'cleared',nimena_v2.has_clearance(c.id,c.version,'final_finance')) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version where c.id=p_case;
 return result;
end $function$
;
notify pgrst,'reload schema';
