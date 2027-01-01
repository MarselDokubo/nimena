create table nimena_v2.collective_test_records(
 id uuid primary key default gen_random_uuid(),case_id uuid not null references nimena_v2.cases(id),version integer not null,
 office text not null check(office='committee'),meeting_reference text not null,resolution_reference text not null,meeting_date date not null,
 evidence_reference text not null,governance_reference text not null,participants integer not null,votes_for integer not null,votes_against integer not null,abstentions integer not null,recusals integer not null,
 outcome text not null check(outcome in ('recommend','recommend_refusal','defer','clarify')),conditions text not null,note text not null,recorded_by uuid not null references auth.users(id),recorded_at timestamptz not null default now(),
 foreign key(case_id,version) references nimena_v2.versions(case_id,version),
 check(participants>=2 and votes_for>=0 and votes_against>=0 and abstentions>=0 and recusals>=0 and votes_for+votes_against+abstentions+recusals=participants)
);
alter table nimena_v2.collective_test_records enable row level security;
revoke all on nimena_v2.collective_test_records from public,anon,authenticated;
create function nimena_v2.assign_test_next_office(p_case uuid,p_target text,p_actor uuid) returns void language plpgsql set search_path='' as $$
declare office_name text; c nimena_v2.cases%rowtype;
begin
 office_name:=case p_target when 'committee_chair' then 'committee_chair' when 'national_chair' then 'national_chair' when 'council' then 'council' else null end;
 if office_name is null then raise exception 'Unsupported test handoff';end if;
 select * into strict c from nimena_v2.cases where id=p_case and test_only;
 insert into nimena_v2.assignments(case_id,office,user_id)
 select c.id,a.office,a.user_id from nimena_v2.appointments a join auth.users u on u.id=a.user_id join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled
 where a.office=office_name and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and a.user_id<>p_actor and a.user_id<>c.initiator_id and a.user_id is distinct from c.applicant_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=a.user_id) and not exists(select 1 from nimena_v2.events e where e.case_id=c.id and e.version=c.version and e.actor_id=a.user_id and e.action in ('record_collective_test','recommend','approve'))
 on conflict(case_id,office,user_id) do nothing;
 if not exists(select 1 from nimena_v2.assignments s join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office join nimena_v2.test_access t on t.user_id=s.user_id and t.enabled join auth.users u on u.id=s.user_id where s.case_id=c.id and s.office=office_name and s.revoked_at is null and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and s.user_id<>p_actor and s.user_id<>c.initiator_id and s.user_id is distinct from c.applicant_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=s.user_id) and not exists(select 1 from nimena_v2.events e where e.case_id=c.id and e.version=c.version and e.actor_id=s.user_id and e.action in ('record_collective_test','recommend','approve'))) then raise exception 'No eligible separate test approver for %',office_name;end if;
end $$;
revoke all on function nimena_v2.assign_test_next_office(uuid,text,uuid) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION nimena_v2.draft_submit_api(p_case uuid, p_version integer, p_declaration text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; v nimena_v2.versions%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.initiator_id<>actor or c.stage<>'draft' or c.version<>p_version then raise exception 'Editable draft required'; end if;
 select * into strict v from nimena_v2.versions where case_id=c.id and version=c.version;
 if not (coalesce(v.snapshot->'completed_sections','[]'::jsonb) @> '["grade","personal","qualifications","experience","memberships","registrations","contributions"]'::jsonb) then raise exception 'Complete all applicable sections'; end if;
 if c.route in ('GM2','CM3') and not (coalesce(v.snapshot->'completed_sections','[]'::jsonb) @> '["maritime","sea"]'::jsonb) then raise exception 'Complete maritime sections'; end if;
 if exists(select 1 from unnest(array['surname','other_names','address','birth_date','sex','origin','residence']) k where length(btrim(coalesce(v.snapshot->'personal_profile'->>k,'')))=0) or length(btrim(coalesce(v.snapshot->>'telephone','')))=0 then raise exception 'Complete personal details'; end if;
 if jsonb_typeof(v.snapshot->'qualification_records') is distinct from 'array' or (c.route not in ('ST2','ST3','AM3') and jsonb_array_length(v.snapshot->'qualification_records')=0) then raise exception 'Qualification records required'; end if;
 if c.route='ST1' and not exists(select 1 from jsonb_array_elements(v.snapshot->'qualification_records') q where q->>'status'='in_progress') then raise exception 'Current academic enrolment required'; end if;
 if c.route in ('GM1','GM3','AM1','AM2') and not exists(select 1 from jsonb_array_elements(v.snapshot->'qualification_records') q where q->>'status'='awarded') then raise exception 'Awarded qualification required'; end if;
 if jsonb_typeof(v.snapshot->'experience_records') is distinct from 'array' then raise exception 'Complete experience section'; end if;
 if not exists(select 1 from storage.objects o where o.bucket_id='nimena-v2-evidence' and not exists(select 1 from nimena_v2.excluded_draft_files f where f.case_id=c.id and f.object_path=o.name) and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=c.id::text and split_part(o.name,'/',3)='passport' and split_part(o.name,'/',4) ~ '[.](jpg|png)$' and o.metadata->>'mimetype' in ('image/jpeg','image/png')) then raise exception 'Passport photograph required'; end if;
 if not nimena_v2.test_route_documents(c.route,array(select split_part(o.name,'/',3) from storage.objects o where o.bucket_id='nimena-v2-evidence' and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=c.id::text and not exists(select 1 from nimena_v2.excluded_draft_files f where f.case_id=c.id and f.object_path=o.name))) then raise exception 'Required supporting documents missing'; end if;
 insert into nimena_v2.evidence(case_id,version,category,object_path,scan_state)
 select c.id,c.version,split_part(o.name,'/',3),o.name,'pending' from storage.objects o where o.bucket_id='nimena-v2-evidence' and not exists(select 1 from nimena_v2.excluded_draft_files f where f.case_id=c.id and f.object_path=o.name) and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=c.id::text and split_part(o.name,'/',3) in ('passport','academic','enrolment','professional','employment','competency','sea_service','safety','portfolio','reference','cpd','other');
 if c.test_only and c.grade in ('student','graduate','associate') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3') then
 if not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Applicant role required'; end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and timing='initial' and enabled) then raise exception 'Initial payment clearance required'; end if;
 if exists(select 1 from unnest(array['full_name','telephone','qualifications','experience']) k where length(btrim(coalesce(v.snapshot->>k,'')))=0) then raise exception 'Complete required fields'; end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details)
 values(c.id,c.version,'intake',actor,'Controlled ordinary-route structural test only',jsonb_build_object('test_only',true,'structural_validation',true)),(c.id,c.version,'initial_finance',actor,'Controlled ordinary-route test; no real payment or tariff waiver',jsonb_build_object('test_only',true,'no_enabled_initial_tariff',true))
 on conflict(case_id,version,kind) do nothing;
 end if;
 return nimena_v2.submit_draft(p_case,p_version,p_declaration);
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.advance(p_case uuid, p_version integer, p_office text, p_action text, p_note text, p_conflict_free boolean)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c nimena_v2.cases%rowtype; a nimena_v2.appointments%rowtype; actor uuid:=auth.uid(); target text; ordinary boolean; event_key bigint;
begin
 if actor is null or (auth.jwt()->>'aal') is distinct from 'aal2' or p_conflict_free is distinct from true then raise exception 'MFA and conflict declaration required'; end if;
 if not exists(select 1 from auth.users where id=actor and email_confirmed_at is not null and not is_anonymous and (banned_until is null or banned_until<=now())) then raise exception 'Verified active account required'; end if;
 if length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Decision reasons required'; end if;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.applicant_id=actor or c.initiator_id=actor then raise exception 'Unavailable or conflicted case'; end if;
 if exists(select 1 from nimena_v2.recusal where case_id=c.id and actor_id=actor) then raise exception 'Recused actor'; end if;
 select * into a from nimena_v2.appointments where user_id=actor and office=p_office and starts_at<=now() and (ends_at is null or ends_at>now()) and revoked_at is null;
 if not found then raise exception 'Current office appointment required'; end if;
 ordinary:=c.grade in ('student','graduate','associate','corporate');
 case
 when c.stage='submitted' and p_office='secretariat' and p_action='start_screening' then target:='screening';
 when c.stage='screening' and p_office='secretariat' and p_action='route' then target:=case when ordinary then 'committee_review' else 'board_review' end;
 when c.stage='committee_review' and ordinary and p_office='committee' and p_action='recommend' then target:='committee_chair';
 when c.stage='board_review' and not ordinary and p_office='board' and p_action='recommend' then target:='board_chair';
 when c.stage='committee_chair' and ordinary and p_office='committee_chair' and p_action='approve' then target:='national_chair';
 when c.stage='board_chair' and not ordinary and p_office='board_chair' and p_action='approve' then target:='national_chair';
 when c.stage='national_chair' and p_office='national_chair' and p_action='approve' then target:='council';
 -- Collective Council decisions and locked final lists require separate transaction services.
 -- Deliberately no single-person approval, list approval or activation shortcut here.
 when c.stage='screening' and p_office='secretariat' and p_action='request_information' then target:='awaiting_information';
 when ((c.stage='committee_chair' and ordinary and p_office='committee_chair') or (c.stage='board_chair' and not ordinary and p_office='board_chair') or (c.stage='national_chair' and p_office='national_chair')) and p_action='return_review' then target:=case when ordinary then 'committee_review' else 'board_review' end;
 else raise exception 'Invalid transition';
 end case;
 if not exists(select 1 from nimena_v2.versions where case_id=c.id and version=c.version and submitted_at is not null) then raise exception 'Submitted version required'; end if;
 if p_action in ('route','recommend','approve') then
   if not nimena_v2.has_clearance(c.id,c.version,'intake') or not nimena_v2.has_clearance(c.id,c.version,'initial_finance') or not nimena_v2.has_clearance(c.id,c.version,'screening') then raise exception 'Intake, initial finance and screening clearance required'; end if;
   if not coalesce(nimena_v2.sponsorship_clear(c.id),false) then raise exception 'Sponsorship clearance required'; end if;
   if c.grade='honorary' and not nimena_v2.has_clearance(c.id,c.version,'nomination') then raise exception 'Nomination clearance required'; end if;
   if not (p_action in ('route','recommend','approve') and c.test_only and c.grade in ('student','graduate','associate') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3') and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='screening' and revoked_at is null and details @> '{"controlled_test":true,"document_review":true}'::jsonb) and nimena_v2.test_evidence_complete(c.id,c.version) and (p_action='route' or exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null and details @> '{"controlled_test":true,"collective_record":true}'::jsonb))) then
   if not exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version) or exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and (scan_state<>'clean' or verified_at is null or sha256 is null)) then raise exception 'Evidence verification incomplete'; end if;
 end if;
   if p_action in ('recommend','approve') and not nimena_v2.has_clearance(c.id,c.version,'review_body') then raise exception 'Recorded collective recommendation required'; end if;
 end if;
 if c.test_only and c.grade in ('student','graduate','associate') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3') and p_action in ('recommend','approve') then
  if p_office<>'committee' and exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and actor_id=actor and office<>p_office and action in ('recommend','approve','record_collective_test')) then raise exception 'Separate approving officer required'; end if;
  perform nimena_v2.assign_test_next_office(c.id,target,actor);
 end if;
 if p_action='return_review' then
   update nimena_v2.clearances set revoked_at=now() where case_id=c.id and version=c.version and kind in ('review_body','council','final_list','conditions','final_finance','recognition') and revoked_at is null;
 end if;
 update nimena_v2.cases set stage=target where id=c.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority)
 values(c.id,c.version,actor,p_office,p_action,c.stage,target,btrim(p_note),jsonb_build_object('appointment',a.authority,'starts_at',a.starts_at,'ends_at',a.ends_at,'conflict_free',true)) returning id into event_key;
 insert into nimena_v2.outbox(event_id,recipient_id,kind) values(event_key,c.initiator_id,'case_status_changed');
 return target;
end $function$
;
create function nimena_v2.record_collective_test(p_case uuid,p_version integer,p_record jsonb,p_conflict_free boolean) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; rid uuid; k text; dt date; n integer; f integer; against integer; abst integer; rec integer;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'committee_review' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate') or not nimena_v2.can_review_case(p_case,p_version,'committee') or p_conflict_free is distinct from true then raise exception 'Assigned Committee controlled test review required';end if;
 if not nimena_v2.test_evidence_complete(c.id,c.version) or not nimena_v2.has_clearance(c.id,c.version,'screening') then raise exception 'Current screening required';end if;
 if jsonb_typeof(p_record) is distinct from 'object' or not p_record @> '{"quorum_confirmed":true,"participation_confirmed":true,"test_only_confirmed":true}'::jsonb then raise exception 'Collective test governance confirmations required';end if;
 foreach k in array array['meeting_reference','resolution_reference','evidence_reference','governance_reference','note'] loop
 if length(btrim(coalesce(p_record->>k,''))) not between 3 and (case when k='note' then 2000 else 300 end) then raise exception 'Missing collective record field: %',k;end if;
 end loop;
 dt:=(p_record->>'meeting_date')::date;
 if dt is null or dt>current_date then raise exception 'Invalid meeting date';end if;
 n:=(p_record->>'participants')::integer;f:=(p_record->>'votes_for')::integer;against:=(p_record->>'votes_against')::integer;abst:=(p_record->>'abstentions')::integer;rec:=(p_record->>'recusals')::integer;
 if n is null or f is null or against is null or abst is null or rec is null or n not between 2 and 10000 or least(f,against,abst,rec)<0 or f+against+abst+rec<>n or f+against=0 then raise exception 'Invalid participation record';end if;
 if p_record->>'outcome' not in ('recommend','recommend_refusal','defer','clarify') or length(coalesce(p_record->>'conditions',''))>2000 then raise exception 'Invalid recommendation';end if;
 insert into nimena_v2.collective_test_records(case_id,version,office,meeting_reference,resolution_reference,meeting_date,evidence_reference,governance_reference,participants,votes_for,votes_against,abstentions,recusals,outcome,conditions,note,recorded_by)
 values(c.id,c.version,'committee',btrim(p_record->>'meeting_reference'),btrim(p_record->>'resolution_reference'),dt,btrim(p_record->>'evidence_reference'),btrim(p_record->>'governance_reference'),n,f,against,abst,rec,p_record->>'outcome',coalesce(p_record->>'conditions',''),btrim(p_record->>'note'),actor) returning id into rid;
 update nimena_v2.clearances set revoked_at=now() where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'committee','record_collective_test','committee_review','committee_review','Controlled meeting record saved; no institutional approval.',jsonb_build_object('record_id',rid,'outcome',p_record->>'outcome','controlled_test',true));
 return rid;
end $$;
create function nimena_v2.forward_collective_test(p_case uuid,p_version integer,p_note text,p_conflict_free boolean) returns text language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; r nimena_v2.collective_test_records%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'committee_review' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate') or not nimena_v2.can_review_case(p_case,p_version,'committee') or p_conflict_free is distinct from true then raise exception 'Assigned Committee controlled test review required';end if;
 select * into r from nimena_v2.collective_test_records where case_id=c.id and version=c.version order by recorded_at desc,id desc limit 1;
 if not found or r.outcome<>'recommend' or exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and action='return_review' and created_at>=r.recorded_at) then raise exception 'Current positive collective test recommendation required';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'review_body',actor,'Controlled collective test record only; no institutional authority',jsonb_build_object('controlled_test',true,'collective_record',true,'record_id',r.id,'meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'conditions',r.conditions))
 on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.advance(c.id,c.version,'committee','recommend',p_note,true);
end $$;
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
 'collective_record',(select jsonb_build_object('meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'meeting_date',r.meeting_date,'evidence_reference',r.evidence_reference,'governance_reference',r.governance_reference,'participants',r.participants,'votes_for',r.votes_for,'votes_against',r.votes_against,'abstentions',r.abstentions,'recusals',r.recusals,'outcome',r.outcome,'conditions',r.conditions,'note',r.note,'recorded_at',r.recorded_at) from nimena_v2.collective_test_records r where r.case_id=c.id and r.version=c.version order by r.recorded_at desc,r.id desc limit 1),'test_screening_ready',nimena_v2.test_evidence_complete(c.id,c.version),'history',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'office',x.office,'action',x.action,'stage',x.to_stage,'note',x.note,'created_at',x.created_at) order by x.id) from nimena_v2.events x where x.case_id=c.id),'[]'::jsonb)) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version left join auth.users u on u.id=c.applicant_id where c.id=p_case;
 return result;
end $function$
;
create function public.v2_record_collective_test(p_case uuid,p_version integer,p_record jsonb,p_conflict_free boolean) returns uuid language sql security invoker set search_path='' as $$ select nimena_v2.record_collective_test(p_case,p_version,p_record,p_conflict_free) $$;
create function public.v2_forward_collective_test(p_case uuid,p_version integer,p_note text,p_conflict_free boolean) returns text language sql security invoker set search_path='' as $$ select nimena_v2.forward_collective_test(p_case,p_version,p_note,p_conflict_free) $$;
revoke all on function nimena_v2.record_collective_test(uuid,integer,jsonb,boolean),nimena_v2.forward_collective_test(uuid,integer,text,boolean),public.v2_record_collective_test(uuid,integer,jsonb,boolean),public.v2_forward_collective_test(uuid,integer,text,boolean) from public,anon,authenticated;
grant execute on function nimena_v2.record_collective_test(uuid,integer,jsonb,boolean),nimena_v2.forward_collective_test(uuid,integer,text,boolean),public.v2_record_collective_test(uuid,integer,jsonb,boolean),public.v2_forward_collective_test(uuid,integer,text,boolean) to authenticated;
notify pgrst,'reload schema';