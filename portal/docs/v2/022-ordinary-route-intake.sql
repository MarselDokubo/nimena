create function nimena_v2.test_route_documents(p_route text,p_categories text[]) returns boolean language sql immutable set search_path='' as $$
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
 else false end,false);
$$;
revoke all on function nimena_v2.test_route_documents(text,text[]) from public,anon,authenticated;
create or replace function nimena_v2.test_evidence_complete(p_case uuid,p_version integer) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from nimena_v2.cases c where c.id=p_case and c.version=p_version and c.test_only and c.grade in ('student','graduate','associate') and nimena_v2.test_route_documents(c.route,array(select e.category from nimena_v2.evidence e where e.case_id=p_case and e.version=p_version)))
 and exists(select 1 from nimena_v2.evidence where case_id=p_case and version=p_version and category='passport')
 and not exists(select 1 from nimena_v2.evidence e left join nimena_v2.test_document_assessments a on a.evidence_id=e.id
 where e.case_id=p_case and e.version=p_version and (e.scan_state='rejected' or a.outcome is distinct from 'accepted_for_test' or e.object_path is null or not exists(select 1 from storage.objects o where o.bucket_id='nimena-v2-evidence' and o.name=e.object_path)));
$$;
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
CREATE OR REPLACE FUNCTION nimena_v2.assess_test_document(p_case uuid, p_version integer, p_evidence uuid, p_outcome text, p_note text, p_conflict_free boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; e nimena_v2.evidence%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'screening' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate') or c.route not in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3') or p_conflict_free is distinct from true or not nimena_v2.can_review_case(p_case,p_version,'secretariat') then raise exception 'Assigned Secretariat controlled ordinary-route screening required'; end if;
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
 if not found or c.version<>p_version or c.stage<>'screening' or not c.test_only or c.grade not in ('student','graduate','associate') or c.route not in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3') or p_conflict_free is distinct from true or not nimena_v2.can_review_case(p_case,p_version,'secretariat') then raise exception 'Assigned Secretariat controlled ordinary-route screening required'; end if;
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
   if not (p_action='route' and p_office='secretariat' and c.test_only and c.grade in ('student','graduate','associate') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3') and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='screening' and revoked_at is null and details @> '{"controlled_test":true,"document_review":true}'::jsonb) and nimena_v2.test_evidence_complete(c.id,c.version)) then
   if not exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version) or exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and (scan_state<>'clean' or verified_at is null or sha256 is null)) then raise exception 'Evidence verification incomplete'; end if;
 end if;
   if p_action in ('recommend','approve') and not nimena_v2.has_clearance(c.id,c.version,'review_body') then raise exception 'Recorded collective recommendation required'; end if;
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
notify pgrst,'reload schema';