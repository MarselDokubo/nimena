create function nimena_v2.fellow_test_checklist(p_case uuid,p_version integer) returns boolean language plpgsql stable set search_path='' as $$
declare c nimena_v2.cases%rowtype; f jsonb; row jsonb; k text; pub_count integer; agm_count integer; corp integer; assoc integer; exp integer;
begin
 select * into c from nimena_v2.cases where id=p_case and version=p_version and grade='fellow' and route='F1' and test_only and discarded_at is null;
 if not found or not exists(select 1 from nimena_v2.directory d join public.user_roles r on r.user_id=d.user_id and r.role='member' and r.revoked_at is null where d.user_id=c.applicant_id and d.grade='corporate' and d.financial_valid_until>now() and nullif(btrim(d.verification_reference),'') is not null) then return false;end if;
 select snapshot->'fellowship_records' into f from nimena_v2.versions where case_id=c.id and version=c.version;
 if jsonb_typeof(f) is distinct from 'object' or f->>'track'<>'standard' then return false;end if;
 foreach k in array array['cv_education','cv_experience','cv_achievements','cv_service','institutional_contribution','professional_contribution','membership_history_reference','experience_reference','service_evidence_reference','contribution_evidence_reference'] loop
 if length(btrim(coalesce(f->>k,''))) not between 3 and 4000 then return false;end if;
 end loop;
 if coalesce(f->>'corporate_years','') !~ '^[0-9]{1,2}$' or coalesce(f->>'associate_years','') !~ '^[0-9]{1,2}$' or coalesce(f->>'postqualification_years','') !~ '^[0-9]{1,2}$' then return false;end if;
 corp:=(f->>'corporate_years')::integer;assoc:=(f->>'associate_years')::integer;exp:=(f->>'postqualification_years')::integer;
 if not (corp>=10 or (corp>=7 and assoc>=5)) or exp<15 then return false;end if;
 if jsonb_typeof(f->'publications') is distinct from 'array' or jsonb_typeof(f->'agms') is distinct from 'array' then return false;end if;
 if jsonb_array_length(f->'publications') not between 5 and 30 or jsonb_array_length(f->'agms') not between 5 and 30 then return false;end if;
 for row in select * from jsonb_array_elements(f->'publications') loop
 foreach k in array array['title','authors','outlet','date','evidence'] loop if length(btrim(coalesce(row->>k,''))) not between 3 and 500 then return false;end if;end loop;
 if row->>'date' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return false;end if;
 begin if (row->>'date')::date>current_date then return false;end if;exception when others then return false;end;
 end loop;
 for row in select * from jsonb_array_elements(f->'agms') loop
 foreach k in array array['event','date','evidence'] loop if length(btrim(coalesce(row->>k,''))) not between 3 and 500 then return false;end if;end loop;
 if row->>'date' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return false;end if;
 begin if (row->>'date')::date>current_date then return false;end if;exception when others then return false;end;
 end loop;
 select count(distinct regexp_replace(lower(btrim(x->>'title')),'[^a-z0-9]+','','g')) into pub_count from jsonb_array_elements(f->'publications') x;
 select count(distinct (x->>'date')::date) into agm_count from jsonb_array_elements(f->'agms') x;
 return pub_count>=5 and agm_count>=5;
end $$;
revoke all on function nimena_v2.fellow_test_checklist(uuid,integer) from public,anon,authenticated;
alter table nimena_v2.collective_test_records drop constraint collective_test_records_office_check;
alter table nimena_v2.collective_test_records add constraint collective_test_records_office_check check(office in ('committee','board'));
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
 when 'F1' then p_categories && array['academic','professional'] and 'portfolio'=any(p_categories)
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
 if c.test_only and c.grade in ('student','graduate','associate','corporate','fellow') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5','F1') then
 if not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Applicant role required'; end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and timing='initial' and enabled) then raise exception 'Initial payment clearance required'; end if;
 if exists(select 1 from unnest(array['full_name','telephone','qualifications','experience']) k where length(btrim(coalesce(v.snapshot->>k,'')))=0) then raise exception 'Complete required fields'; end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details)
 values(c.id,c.version,'intake',actor,'Controlled ordinary-route structural test only',jsonb_build_object('test_only',true,'structural_validation',true)),(c.id,c.version,'initial_finance',actor,'Controlled ordinary-route test; no real payment or tariff waiver',jsonb_build_object('test_only',true,'no_enabled_initial_tariff',true))
 on conflict(case_id,version,kind) do nothing;
 end if;
 if c.grade='fellow' and not nimena_v2.fellow_test_checklist(c.id,c.version) then raise exception 'Fellowship standard-route checklist incomplete';end if;
 if c.grade in ('corporate','fellow') and (select count(distinct en.slot) from nimena_v2.endorsements en where en.case_id=c.id and en.version=c.version and en.state='requested' and nimena_v2.sponsor_eligible(c.id,en.person_id,true))<>2 then raise exception 'Select two eligible sponsors before submission';end if;
 result:=nimena_v2.submit_draft(p_case,p_version,p_declaration);
 if c.grade in ('corporate','fellow') then for req in select id from nimena_v2.endorsements where case_id=c.id and version=c.version and state='requested' loop perform nimena_v2.notify_sponsor(c.id,c.version,req.id,actor);end loop;end if;
 return result;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.test_evidence_complete(p_case uuid, p_version integer)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select exists(select 1 from nimena_v2.cases c where c.id=p_case and c.version=p_version and c.test_only and c.grade in ('student','graduate','associate','corporate','fellow') and (c.grade<>'fellow' or nimena_v2.fellow_test_checklist(c.id,c.version)) and nimena_v2.test_route_documents(c.route,array(select e.category from nimena_v2.evidence e where e.case_id=p_case and e.version=p_version)))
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
 if not found or c.stage<>'screening' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow') or c.route not in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5','F1') or p_conflict_free is distinct from true or not nimena_v2.can_review_case(p_case,p_version,'secretariat') then raise exception 'Assigned Secretariat controlled ordinary-route screening required'; end if;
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
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; v nimena_v2.versions%rowtype; target_office text;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.stage<>'screening' or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow') or c.route not in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5','F1') or p_conflict_free is distinct from true or not nimena_v2.can_review_case(p_case,p_version,'secretariat') then raise exception 'Assigned Secretariat controlled ordinary-route screening required'; end if;
 if p_complete is distinct from true or p_route_checked is distinct from true or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Completeness, route review and reasons required'; end if;
 select * into strict v from nimena_v2.versions where case_id=c.id and version=c.version;
 if not (coalesce(v.snapshot->'completed_sections','[]'::jsonb) @> '["grade","personal","qualifications","experience","memberships","registrations","contributions","documents"]'::jsonb) or (c.route in ('GM1','GM3','AM1','AM2') and not exists(select 1 from jsonb_array_elements(v.snapshot->'qualification_records') r where r->>'status'='awarded')) or (c.route='ST1' and not exists(select 1 from jsonb_array_elements(v.snapshot->'qualification_records') r where r->>'status'='in_progress')) then raise exception 'Completed sections and route-appropriate qualification status required'; end if;
 if not nimena_v2.test_evidence_complete(c.id,c.version) then raise exception 'All test documents must be assessed and accepted'; end if;
 if not nimena_v2.has_clearance(c.id,c.version,'intake') or not nimena_v2.has_clearance(c.id,c.version,'initial_finance') then raise exception 'Intake and finance clearance required'; end if;
 if not coalesce(nimena_v2.sponsorship_clear(c.id),false) then raise exception 'Sponsorship clearance required';end if;
 target_office:=case when c.grade='fellow' then 'board' else 'committee' end;
 insert into nimena_v2.assignments(case_id,office,user_id)
 select c.id,a.office,a.user_id from nimena_v2.appointments a join auth.users u on u.id=a.user_id join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled
 where a.office=target_office and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and a.user_id<>actor and a.user_id<>c.initiator_id and a.user_id is distinct from c.applicant_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=a.user_id)
 on conflict(case_id,office,user_id) do nothing;
 if not exists(select 1 from nimena_v2.assignments s join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office join nimena_v2.test_access t on t.user_id=s.user_id and t.enabled join auth.users u on u.id=s.user_id where s.case_id=c.id and s.office=target_office and s.revoked_at is null and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and s.user_id<>actor and s.user_id<>c.initiator_id and s.user_id is distinct from c.applicant_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=s.user_id)) then raise exception 'No eligible assigned test review body'; end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'screening',actor,'Controlled route screening only; no institutional or malware clearance',jsonb_build_object('controlled_test',true,'document_review',true,'completeness_confirmed',true,'route_reviewed',true,'note',btrim(p_note)))
 on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.advance(c.id,c.version,'secretariat','route',p_note,true);
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.assign_test_next_office(p_case uuid, p_target text, p_actor uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare office_name text; c nimena_v2.cases%rowtype;
begin
 office_name:=case p_target when 'committee_chair' then 'committee_chair' when 'board_chair' then 'board_chair' when 'national_chair' then 'national_chair' when 'council' then 'council' when 'final_list' then 'council_chair' when 'conditions' then 'finance' else null end;
 if office_name is null then raise exception 'Unsupported test handoff';end if;
 select * into strict c from nimena_v2.cases where id=p_case and test_only;
 insert into nimena_v2.assignments(case_id,office,user_id)
 select c.id,a.office,a.user_id from nimena_v2.appointments a join auth.users u on u.id=a.user_id join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled
 where a.office=office_name and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and a.user_id<>p_actor and a.user_id<>c.initiator_id and a.user_id is distinct from c.applicant_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=a.user_id) and not exists(select 1 from nimena_v2.events e where e.case_id=c.id and e.version=c.version and e.actor_id=a.user_id and (e.action in ('record_collective_test','recommend','approve','approve_final_list') or (e.office='council' and e.action in ('approved','approved_with_conditions'))))
 on conflict(case_id,office,user_id) do nothing;
 if not exists(select 1 from nimena_v2.assignments s join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office join nimena_v2.test_access t on t.user_id=s.user_id and t.enabled join auth.users u on u.id=s.user_id where s.case_id=c.id and s.office=office_name and s.revoked_at is null and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and s.user_id<>p_actor and s.user_id<>c.initiator_id and s.user_id is distinct from c.applicant_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=s.user_id) and not exists(select 1 from nimena_v2.events e where e.case_id=c.id and e.version=c.version and e.actor_id=s.user_id and (e.action in ('record_collective_test','recommend','approve','approve_final_list') or (e.office='council' and e.action in ('approved','approved_with_conditions'))))) then raise exception 'No eligible separate test approver for %',office_name;end if;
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
 ordinary:=c.grade in ('student','graduate','associate','corporate','fellow');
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
   if not (p_action in ('route','recommend','approve') and c.test_only and c.grade in ('student','graduate','associate','corporate','fellow') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5','F1') and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='screening' and revoked_at is null and details @> '{"controlled_test":true,"document_review":true}'::jsonb) and nimena_v2.test_evidence_complete(c.id,c.version) and (p_action='route' or exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null and details @> '{"controlled_test":true,"collective_record":true}'::jsonb))) then
   if not exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version) or exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and (scan_state<>'clean' or verified_at is null or sha256 is null)) then raise exception 'Evidence verification incomplete'; end if;
 end if;
   if p_action in ('recommend','approve') and not nimena_v2.has_clearance(c.id,c.version,'review_body') then raise exception 'Recorded collective recommendation required'; end if;
 end if;
 if c.test_only and c.grade in ('student','graduate','associate','corporate','fellow') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5','F1') and p_action in ('recommend','approve') then
  if p_office not in ('committee','board') and exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and actor_id=actor and office<>p_office and action in ('recommend','approve','record_collective_test')) then raise exception 'Separate approving officer required'; end if;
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
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; rid uuid; k text; dt date; n integer; f integer; against integer; abst integer; rec integer; body_office text; body_stage text;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 body_office:=case when c.grade='fellow' then 'board' else 'committee' end;
 body_stage:=case when c.grade='fellow' then 'board_review' else 'committee_review' end;
 if not found or c.stage<>body_stage or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow') or not nimena_v2.can_review_case(p_case,p_version,body_office) or p_conflict_free is distinct from true then raise exception 'Assigned review-body controlled test review required';end if;
 if not coalesce(nimena_v2.sponsorship_clear(c.id),false) then raise exception 'Sponsorship clearance required';end if;
 if not nimena_v2.test_evidence_complete(c.id,c.version) or not nimena_v2.has_clearance(c.id,c.version,'screening') then raise exception 'Current screening required';end if;
 if jsonb_typeof(p_record) is distinct from 'object' or not p_record @> '{"quorum_confirmed":true,"participation_confirmed":true,"test_only_confirmed":true}'::jsonb then raise exception 'Collective test governance confirmations required';end if;
 foreach k in array array['meeting_reference','resolution_reference','evidence_reference','governance_reference','note'] loop
 if length(btrim(coalesce(p_record->>k,''))) not between 3 and (case when k='note' then 2000 else 300 end) then raise exception 'Missing collective record field: %',k;end if;
 end loop;
 dt:=(p_record->>'meeting_date')::date;
 if dt is null or dt>current_date then raise exception 'Invalid meeting date';end if;
 n:=(p_record->>'participants')::integer;f:=(p_record->>'votes_for')::integer;against:=(p_record->>'votes_against')::integer;abst:=(p_record->>'abstentions')::integer;rec:=(p_record->>'recusals')::integer;
 if n is null or f is null or against is null or abst is null or rec is null or n not between 2 and 10000 or least(f,against,abst,rec)<0 or f+against+abst+rec<>n or f+against=0 then raise exception 'Invalid participation record';end if;
 if body_office='board' and 3*f<2*(f+against) then raise exception 'Board recommendation requires two-thirds of members present and voting';end if;
 if p_record->>'outcome' not in ('recommend','recommend_refusal','defer','clarify') or length(coalesce(p_record->>'conditions',''))>2000 then raise exception 'Invalid recommendation';end if;
 insert into nimena_v2.collective_test_records(case_id,version,office,meeting_reference,resolution_reference,meeting_date,evidence_reference,governance_reference,participants,votes_for,votes_against,abstentions,recusals,outcome,conditions,note,recorded_by)
 values(c.id,c.version,body_office,btrim(p_record->>'meeting_reference'),btrim(p_record->>'resolution_reference'),dt,btrim(p_record->>'evidence_reference'),btrim(p_record->>'governance_reference'),n,f,against,abst,rec,p_record->>'outcome',coalesce(p_record->>'conditions',''),btrim(p_record->>'note'),actor) returning id into rid;
 update nimena_v2.clearances set revoked_at=now() where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,body_office,'record_collective_test',body_stage,body_stage,'Controlled meeting record saved; no institutional approval.',jsonb_build_object('record_id',rid,'outcome',p_record->>'outcome','controlled_test',true));
 return rid;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.forward_collective_test(p_case uuid, p_version integer, p_note text, p_conflict_free boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; r nimena_v2.collective_test_records%rowtype; body_office text; body_stage text;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 body_office:=case when c.grade='fellow' then 'board' else 'committee' end;
 body_stage:=case when c.grade='fellow' then 'board_review' else 'committee_review' end;
 if not found or c.stage<>body_stage or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow') or not nimena_v2.can_review_case(p_case,p_version,body_office) or p_conflict_free is distinct from true then raise exception 'Assigned review-body controlled test review required';end if;
 select * into r from nimena_v2.collective_test_records where case_id=c.id and version=c.version and office=body_office order by recorded_at desc,id desc limit 1;
 if not found or r.outcome<>'recommend' or exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and action='return_review' and created_at>=r.recorded_at) then raise exception 'Current positive collective test recommendation required';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'review_body',actor,'Controlled collective test record only; no institutional authority',jsonb_build_object('controlled_test',true,'collective_record',true,'record_id',r.id,'meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'conditions',r.conditions))
 on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.advance(c.id,c.version,body_office,'recommend',p_note,true);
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
 if not (c.test_only and c.grade in ('student','graduate','associate','corporate','fellow') and nimena_v2.test_evidence_complete(c.id,c.version) and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='screening' and revoked_at is null and details @> '{"controlled_test":true,"document_review":true}'::jsonb) and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null and details @> '{"controlled_test":true,"collective_record":true}'::jsonb)) then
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
 if not found or c.stage<>'council' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow') or not nimena_v2.can_review_case(p_case,p_version,'council') or p_conflict_free is distinct from true or not exists(select 1 from nimena_v2.appointments a where a.user_id=actor and a.office='council' and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now())) then raise exception 'Assigned Council controlled test review required';end if;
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
 if not found or c.stage<>'final_list' or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow') or not nimena_v2.can_review_case(c.id,c.version,'council') then raise exception 'Current assigned Council-approved case required';end if;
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
notify pgrst,'reload schema';