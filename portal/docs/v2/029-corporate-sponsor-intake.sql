CREATE OR REPLACE FUNCTION nimena_v2.test_route_documents(p_route text, p_categories text[])
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select coalesce(case p_route
 when 'ST1' then 'enrolment'=any(p_categories)
 when 'ST2' then 'enrolment'=any(p_categories)
 when 'ST3' then p_categories && array['enrolment','employment']
 when 'GM1' then 'academic'=any(p_categories)
 when 'GM2' then 'competency'=any(p_categories) and p_categories && array['enrolment','sea_service']
 when 'GM3' then p_categories @> array['academic','employment']
 when 'AM1' then p_categories @> array['academic','employment']
 when 'AM2' then p_categories @> array['academic','employment']
 when 'AM3' then p_categories @> array['employment','portfolio']
 when 'CM1' then p_categories @> array['professional','employment','reference']
 when 'CM2' then p_categories @> array['academic','employment','portfolio','reference']
 when 'CM3' then p_categories @> array['competency','sea_service','safety','portfolio','cpd','reference']
 when 'CM4' then p_categories @> array['academic','employment','portfolio','reference']
 when 'CM5' then p_categories @> array['professional','employment','reference']
 else false end,false);
$function$
;
CREATE OR REPLACE FUNCTION nimena_v2.draft_submit_api(p_case uuid, p_version integer, p_declaration text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; v nimena_v2.versions%rowtype; result text; req record;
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
 if c.test_only and c.grade in ('student','graduate','associate','corporate') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5') then
 if not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Applicant role required'; end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and timing='initial' and enabled) then raise exception 'Initial payment clearance required'; end if;
 if exists(select 1 from unnest(array['full_name','telephone','qualifications','experience']) k where length(btrim(coalesce(v.snapshot->>k,'')))=0) then raise exception 'Complete required fields'; end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details)
 values(c.id,c.version,'intake',actor,'Controlled ordinary-route structural test only',jsonb_build_object('test_only',true,'structural_validation',true)),(c.id,c.version,'initial_finance',actor,'Controlled ordinary-route test; no real payment or tariff waiver',jsonb_build_object('test_only',true,'no_enabled_initial_tariff',true))
 on conflict(case_id,version,kind) do nothing;
 end if;
 if c.grade='corporate' and (select count(distinct en.slot) from nimena_v2.endorsements en where en.case_id=c.id and en.version=c.version and en.state='requested' and nimena_v2.sponsor_eligible(c.id,en.person_id,true))<>2 then raise exception 'Select two eligible Corporate sponsors before submission';end if;
 result:=nimena_v2.submit_draft(p_case,p_version,p_declaration);
 if c.grade in ('corporate','fellow') then for req in select id from nimena_v2.endorsements where case_id=c.id and version=c.version and state='requested' loop perform nimena_v2.notify_sponsor(c.id,c.version,req.id,actor);end loop;end if;
 return result;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.claim_mail()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 with eligible as (
 select o.id,u.email,c.reference,c.id as case_id,o.kind,e.to_stage
 from nimena_v2.outbox o join nimena_v2.events e on e.id=o.event_id join nimena_v2.cases c on c.id=e.case_id join auth.users u on u.id=o.recipient_id join nimena_v2.test_access t on t.user_id=u.id and t.enabled
 where o.state in ('pending','failed') and o.attempts<5 and o.next_attempt_at<=now() and (o.lease_until is null or o.lease_until<now()) and e.created_at>now()-interval '23 hours' and c.test_only and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and u.email is not null
 and ((o.kind='sponsor_request' and c.version=e.version and c.stage in ('submitted','screening') and exists(select 1 from nimena_v2.endorsements en join nimena_v2.directory d on d.person_id=en.person_id where en.id::text=e.authority->>'endorsement_id' and en.case_id=c.id and en.version=c.version and en.state in ('requested','under_review','clarification_required') and d.user_id=u.id and nimena_v2.sponsor_eligible(c.id,d.person_id,false))) or (o.kind<>'action_required' and o.kind<>'sponsor_request' and c.initiator_id=u.id) or (o.kind='action_required' and c.stage=e.to_stage and c.version=e.version and u.id<>c.initiator_id and u.id is distinct from c.applicant_id and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=u.id) and exists(select 1 from nimena_v2.assignments a join nimena_v2.appointments ap on ap.user_id=a.user_id and ap.office=a.office where a.case_id=c.id and a.user_id=u.id and a.revoked_at is null and ap.revoked_at is null and ap.starts_at<=now() and (ap.ends_at is null or ap.ends_at>now()) and a.office=case c.stage when 'submitted' then 'secretariat' when 'screening' then 'secretariat' when 'committee_review' then 'committee' when 'committee_chair' then 'committee_chair' when 'board_review' then 'board' when 'board_chair' then 'board_chair' when 'national_chair' then 'national_chair' when 'council' then 'council' when 'final_list' then 'council_chair' when 'conditions' then 'finance' end)))
 order by o.next_attempt_at,o.id limit 5 for update of o skip locked
 ), claimed as (update nimena_v2.outbox o set attempts=o.attempts+1,lease_token=gen_random_uuid(),lease_until=now()+interval '2 minutes' from eligible x where o.id=x.id returning o.id,o.lease_token,x.email,x.reference,x.case_id,x.kind,x.to_stage)
 select coalesce(jsonb_agg(to_jsonb(claimed)),'[]'::jsonb) into result from claimed;
 return result;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.notifications()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=nimena_v2.verified_actor(); result jsonb;
begin
 select coalesce(jsonb_agg(to_jsonb(x) order by x.event_id desc),'[]'::jsonb) into result from
 (select o.id,o.event_id,o.kind,o.read_at,c.id as case_id,c.reference,e.to_stage,e.created_at
 from nimena_v2.outbox o join nimena_v2.events e on e.id=o.event_id join nimena_v2.cases c on c.id=e.case_id
 where o.recipient_id=u and (c.initiator_id=u or (o.kind='sponsor_request' and nimena_v2.sponsor_can_read(c.id,c.version,null) and c.version=e.version) or ((auth.jwt()->>'aal')='aal2' and exists(select 1 from nimena_v2.assignments s join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office where s.case_id=c.id and s.user_id=u and s.revoked_at is null and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now())) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=u)))
 order by e.id desc limit 100) x;
 return result;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.test_evidence_complete(p_case uuid, p_version integer)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select 1 from nimena_v2.cases c where c.id=p_case and c.version=p_version and c.test_only and c.grade in ('student','graduate','associate','corporate') and nimena_v2.test_route_documents(c.route,array(select e.category from nimena_v2.evidence e where e.case_id=p_case and e.version=p_version)))
 and exists(select 1 from nimena_v2.evidence where case_id=p_case and version=p_version and category='passport')
 and not exists(select 1 from nimena_v2.evidence e left join nimena_v2.test_document_assessments a on a.evidence_id=e.id
 where e.case_id=p_case and e.version=p_version and (e.scan_state='rejected' or a.outcome is distinct from 'accepted_for_test' or e.object_path is null or not exists(select 1 from storage.objects o where o.bucket_id='nimena-v2-evidence' and o.name=e.object_path)));
$function$
;
CREATE OR REPLACE FUNCTION nimena_v2.assess_test_document(p_case uuid, p_version integer, p_evidence uuid, p_outcome text, p_note text, p_conflict_free boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; e nimena_v2.evidence%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'screening' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate') or c.route not in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5') or p_conflict_free is distinct from true or not nimena_v2.can_review_case(p_case,p_version,'secretariat') then raise exception 'Assigned Secretariat controlled ordinary-route screening required'; end if;
 if p_outcome not in ('accepted_for_test','needs_information') or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Assessment and reasons required'; end if;
 select * into e from nimena_v2.evidence where id=p_evidence and case_id=p_case and version=p_version;
 if not found or e.scan_state='rejected' or not exists(select 1 from storage.objects where bucket_id='nimena-v2-evidence' and name=e.object_path) then raise exception 'Evidence unavailable'; end if;
 insert into nimena_v2.test_document_assessments(evidence_id,outcome,note,actor_id) values(e.id,p_outcome,btrim(p_note),actor)
 on conflict(evidence_id) do update set outcome=excluded.outcome,note=excluded.note,actor_id=excluded.actor_id,assessed_at=now();
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'secretariat','test_document_assessment','screening','screening',btrim(p_note),jsonb_build_object('evidence_id',e.id,'outcome',p_outcome,'controlled_test',true,'not_malware_verification',true));
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.complete_test_screening(p_case uuid, p_version integer, p_complete boolean, p_route_checked boolean, p_note text, p_conflict_free boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; v nimena_v2.versions%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.stage<>'screening' or not c.test_only or c.grade not in ('student','graduate','associate','corporate') or c.route not in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5') or p_conflict_free is distinct from true or not nimena_v2.can_review_case(p_case,p_version,'secretariat') then raise exception 'Assigned Secretariat controlled ordinary-route screening required'; end if;
 if p_complete is distinct from true or p_route_checked is distinct from true or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Completeness, route review and reasons required'; end if;
 select * into strict v from nimena_v2.versions where case_id=c.id and version=c.version;
 if not (coalesce(v.snapshot->'completed_sections','[]'::jsonb) @> '["grade","personal","qualifications","experience","memberships","registrations","contributions","documents"]'::jsonb) or (c.route in ('GM1','GM3','AM1','AM2') and not exists(select 1 from jsonb_array_elements(v.snapshot->'qualification_records') r where r->>'status'='awarded')) or (c.route='ST1' and not exists(select 1 from jsonb_array_elements(v.snapshot->'qualification_records') r where r->>'status'='in_progress')) then raise exception 'Completed sections and route-appropriate qualification status required'; end if;
 if not nimena_v2.test_evidence_complete(c.id,c.version) then raise exception 'All test documents must be assessed and accepted'; end if;
 if not nimena_v2.has_clearance(c.id,c.version,'intake') or not nimena_v2.has_clearance(c.id,c.version,'initial_finance') then raise exception 'Intake and finance clearance required'; end if;
 insert into nimena_v2.assignments(case_id,office,user_id)
 select c.id,a.office,a.user_id from nimena_v2.appointments a join auth.users u on u.id=a.user_id join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled
 where a.office='committee' and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and a.user_id<>actor and a.user_id<>c.initiator_id and a.user_id is distinct from c.applicant_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=a.user_id)
 on conflict(case_id,office,user_id) do nothing;
 if not exists(select 1 from nimena_v2.assignments s join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office join nimena_v2.test_access t on t.user_id=s.user_id and t.enabled join auth.users u on u.id=s.user_id where s.case_id=c.id and s.office='committee' and s.revoked_at is null and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and s.user_id<>actor and s.user_id<>c.initiator_id and s.user_id is distinct from c.applicant_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=s.user_id)) then raise exception 'No eligible Committee test reviewer'; end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'screening',actor,'Controlled ordinary-route screening only; no institutional or malware clearance',jsonb_build_object('controlled_test',true,'document_review',true,'completeness_confirmed',true,'route_reviewed',true,'note',btrim(p_note)))
 on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.advance(c.id,c.version,'secretariat','route',p_note,true);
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
   if not (p_action in ('route','recommend','approve') and c.test_only and c.grade in ('student','graduate','associate','corporate') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5') and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='screening' and revoked_at is null and details @> '{"controlled_test":true,"document_review":true}'::jsonb) and nimena_v2.test_evidence_complete(c.id,c.version) and (p_action='route' or exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null and details @> '{"controlled_test":true,"collective_record":true}'::jsonb))) then
   if not exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version) or exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and (scan_state<>'clean' or verified_at is null or sha256 is null)) then raise exception 'Evidence verification incomplete'; end if;
 end if;
   if p_action in ('recommend','approve') and not nimena_v2.has_clearance(c.id,c.version,'review_body') then raise exception 'Recorded collective recommendation required'; end if;
 end if;
 if c.test_only and c.grade in ('student','graduate','associate','corporate') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5') and p_action in ('recommend','approve') then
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
CREATE OR REPLACE FUNCTION nimena_v2.record_collective_test(p_case uuid, p_version integer, p_record jsonb, p_conflict_free boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; rid uuid; k text; dt date; n integer; f integer; against integer; abst integer; rec integer;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'committee_review' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate') or not nimena_v2.can_review_case(p_case,p_version,'committee') or p_conflict_free is distinct from true then raise exception 'Assigned Committee controlled test review required';end if;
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
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.forward_collective_test(p_case uuid, p_version integer, p_note text, p_conflict_free boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; r nimena_v2.collective_test_records%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'committee_review' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate') or not nimena_v2.can_review_case(p_case,p_version,'committee') or p_conflict_free is distinct from true then raise exception 'Assigned Committee controlled test review required';end if;
 select * into r from nimena_v2.collective_test_records where case_id=c.id and version=c.version order by recorded_at desc,id desc limit 1;
 if not found or r.outcome<>'recommend' or exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and action='return_review' and created_at>=r.recorded_at) then raise exception 'Current positive collective test recommendation required';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'review_body',actor,'Controlled collective test record only; no institutional authority',jsonb_build_object('controlled_test',true,'collective_record',true,'record_id',r.id,'meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'conditions',r.conditions))
 on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.advance(c.id,c.version,'committee','recommend',p_note,true);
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
 if c.grade='honorary' and not nimena_v2.has_clearance(c.id,c.version,'nomination') then raise exception 'Nomination hold'; end if;
 if not (c.test_only and c.grade in ('student','graduate','associate','corporate') and nimena_v2.test_evidence_complete(c.id,c.version) and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='screening' and revoked_at is null and details @> '{"controlled_test":true,"document_review":true}'::jsonb) and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null and details @> '{"controlled_test":true,"collective_record":true}'::jsonb)) then
 if not exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version) or exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and (scan_state<>'clean' or verified_at is null or sha256 is null)) then raise exception 'Evidence verification incomplete'; end if;
 end if;
 if not exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and office='national_chair' and action='approve' and to_stage='council') then raise exception 'National Chairman approval missing'; end if;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.record_test_council(p_case uuid, p_version integer, p_record jsonb, p_conflict_free boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; dt date; k text; outcome text; conditions text; n integer; f integer; against integer; abst integer; rec integer;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'council' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate') or not nimena_v2.can_review_case(p_case,p_version,'council') or p_conflict_free is distinct from true or not exists(select 1 from nimena_v2.appointments a where a.user_id=actor and a.office='council' and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now())) then raise exception 'Assigned Council controlled test review required';end if;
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
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'council',actor,'Controlled Council meeting exercise only; no institutional authority',jsonb_build_object('controlled_test',true,'meeting_reference',btrim(p_record->>'meeting_reference'),'resolution_reference',btrim(p_record->>'resolution_reference'),'meeting_date',dt::text,'outcome',outcome,'conditions',conditions,'quorum_verified',true,'participation_verified',true,'conflicts_checked',true,'minutes_reference',p_record->>'evidence_reference','governance_reference',p_record->>'governance_reference','participants',n,'votes_for',f,'votes_against',against,'abstentions',abst,'recusals',rec))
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
 if not found or c.stage<>'final_list' or not c.test_only or c.grade not in ('student','graduate','associate','corporate') or not nimena_v2.can_review_case(c.id,c.version,'council') then raise exception 'Current assigned Council-approved case required';end if;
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
 where c.id=p_case and c.version=p_version and c.test_only and c.stage in ('conditions','active') and c.discarded_at is null and c.grade in ('student','graduate','associate','corporate') and c.initiator_id<>s.user_id and c.applicant_id is distinct from s.user_id
 and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=s.user_id)
 );
$function$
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
 if not found or c.stage<>'conditions' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate') or not nimena_v2.can_review_case(p_case,p_version,'secretariat') or p_conflict_free is distinct from true or p_conditions_checked is distinct from true or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Assigned Secretariat controlled activation required';end if;
 if p_date is null or p_date>current_date then raise exception 'Effective date not reached';end if;
 if not nimena_v2.has_clearance(c.id,c.version,'final_list') or not nimena_v2.has_clearance(c.id,c.version,'final_finance') or not exists(select 1 from nimena_v2.clearances f where f.case_id=c.id and f.version=c.version and f.kind='final_finance' and f.verified_by<>actor and f.revoked_at is null and f.details @> '{"controlled_test":true,"no_enabled_tariff":true}'::jsonb) then raise exception 'Separate controlled Finance clearance required';end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and enabled) or exists(select 1 from nimena_v2.invoices where case_id=c.id) then raise exception 'Real tariff or invoice requires actual finance processing';end if;
 select conditions into cond from nimena_v2.council_decisions where case_id=c.id and version=c.version and outcome in ('approved','approved_with_conditions') order by recorded_at desc,id desc limit 1;
 if not found then raise exception 'Council decision required';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'conditions',actor,'Controlled test conditions only; no institutional authority',jsonb_build_object('controlled_test',true,'effective_date',p_date::text,'recorded_conditions',coalesce(cond,''),'note',btrim(p_note))) on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.activate(c.id,c.version,p_note,true);
end $function$
;
notify pgrst,'reload schema';