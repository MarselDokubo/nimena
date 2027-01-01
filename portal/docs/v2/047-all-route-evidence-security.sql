-- Extend the existing trusted scan and independent verification pipeline to all controlled routes. No scan can be synthesized by a reviewer.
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
 if not found or e.scan_state<>'clean' or e.sha256 is null or not exists(select 1 from storage.objects where bucket_id='nimena-v2-evidence' and name=e.object_path) then raise exception 'Evidence unavailable'; end if;
 insert into nimena_v2.test_document_assessments(evidence_id,outcome,note,actor_id) values(e.id,p_outcome,btrim(p_note),actor)
 on conflict(evidence_id) do update set outcome=excluded.outcome,note=excluded.note,actor_id=excluded.actor_id,assessed_at=now();
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'secretariat','test_document_assessment','screening','screening',btrim(p_note),jsonb_build_object('evidence_id',e.id,'outcome',p_outcome,'controlled_test',true,'not_malware_verification',true));
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.can_read_review_object(p_path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select exists(select 1 from nimena_v2.evidence e where e.object_path=p_path and e.scan_state='clean' and e.sha256 is not null and nimena_v2.can_review_case(e.case_id,e.version,null));
$function$
;
CREATE OR REPLACE FUNCTION nimena_v2.honorary_record_scan(p_case uuid, p_version integer, p_evidence uuid, p_actor uuid, p_path text, p_digest text, p_verdict text, p_engine text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c nimena_v2.cases%rowtype; e nimena_v2.evidence%rowtype;
begin
 if p_digest is null or p_digest !~ '^[a-f0-9]{64}$' or p_verdict is null or p_verdict not in ('clean','rejected') or length(btrim(coalesce(p_engine,''))) not between 3 and 200 then raise exception 'Valid trusted scanner result required';end if;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.grade not in ('student','graduate','associate','corporate','fellow','honorary') or c.stage<>'screening' or not c.test_only or c.discarded_at is not null or not nimena_v2.honorary_staff(p_actor,'secretariat') or p_actor=c.initiator_id or exists(select 1 from nimena_v2.recusal where case_id=c.id and actor_id=p_actor) or not exists(select 1 from nimena_v2.assignments where case_id=c.id and office='secretariat' and user_id=p_actor and revoked_at is null) then raise exception 'Current assigned Secretariat scanner request required';end if;
 select * into e from nimena_v2.evidence where id=p_evidence and case_id=c.id and version=c.version for update;
 if not found or e.scan_state<>'pending' or e.object_path is distinct from p_path or not exists(select 1 from storage.objects where bucket_id='nimena-v2-evidence' and name=p_path) then raise exception 'Pending immutable evidence required';end if;
 update nimena_v2.evidence set scan_state=p_verdict,sha256=p_digest where id=e.id;
 insert into nimena_v2.evidence_scan_audit(evidence_id,actor_id,digest,verdict,engine) values(e.id,p_actor,p_digest,p_verdict,btrim(p_engine));
 insert into nimena_v2.operations_audit(actor_id,action,details) values(p_actor,'controlled_evidence_scan',jsonb_build_object('case_id',c.id,'version',c.version,'evidence_id',e.id,'verdict',p_verdict,'digest',p_digest,'engine',p_engine));
 return true;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.honorary_scan_target(p_case uuid, p_version integer, p_evidence uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); e nimena_v2.evidence%rowtype;
begin
 if not nimena_v2.can_review_case(p_case,p_version,'secretariat') or not nimena_v2.honorary_staff(actor,'secretariat') then raise exception 'Assigned Secretariat MFA required';end if;
 select e1.* into e from nimena_v2.evidence e1 join nimena_v2.cases c on c.id=e1.case_id and c.version=e1.version where e1.id=p_evidence and c.id=p_case and c.version=p_version and c.grade in ('student','graduate','associate','corporate','fellow','honorary') and c.stage='screening' and c.test_only and e1.scan_state='pending' and e1.object_path is not null;
 if not found then raise exception 'Pending assigned evidence required';end if;
 return jsonb_build_object('path',e.object_path,'actor',actor);
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.honorary_verify_evidence(p_case uuid, p_version integer, p_evidence uuid, p_reference text, p_note text, p_conflict_free boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; e nimena_v2.evidence%rowtype;
begin
 if p_conflict_free is distinct from true or not nimena_v2.can_review_case(p_case,p_version,'secretariat') or not nimena_v2.honorary_staff(actor,'secretariat') or length(btrim(coalesce(p_reference,''))) not between 3 and 500 or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Independent assigned Secretariat verification and reference required';end if;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.grade not in ('student','graduate','associate','corporate','fellow','honorary') or c.stage<>'screening' or not c.test_only then raise exception 'Current controlled screening required';end if;
 select * into e from nimena_v2.evidence where id=p_evidence and case_id=c.id and version=c.version for update;
 if not found or e.scan_state<>'clean' or e.verified_at is not null or e.sha256 is null or not exists(select 1 from nimena_v2.evidence_scan_audit a where a.evidence_id=e.id and a.digest=e.sha256 and a.verdict='clean') then raise exception 'Trusted clean scan required before independent verification';end if;
 update nimena_v2.evidence set verified_at=now(),verified_by=actor,verification_method='Controlled test reviewer recorded reference: '||btrim(p_reference) where id=e.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'secretariat','controlled_document_verified','screening','screening',btrim(p_note),jsonb_build_object('reference',btrim(p_reference),'evidence_id',e.id,'digest',e.sha256,'test_only',true));
 return true;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.review_evidence_path(p_case uuid, p_version integer, p_office text, p_evidence uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); result text;
begin
 if p_office is null or not nimena_v2.can_review_case(p_case,p_version,p_office) then raise exception 'Authorized assigned reviewer with MFA required'; end if;
 select object_path into result from nimena_v2.evidence where id=p_evidence and case_id=p_case and version=p_version and scan_state='clean' and sha256 is not null;
 return result;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.sponsor_can_read(p_case uuid, p_version integer, p_evidence uuid DEFAULT NULL::uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce((auth.jwt()->>'aal')='aal2',false) and exists(select 1 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version join nimena_v2.endorsements e on e.case_id=c.id and e.version=c.version join nimena_v2.directory d on d.person_id=e.person_id
 where c.id=p_case and c.version=p_version and c.stage in ('submitted','screening','committee_review','committee_chair','board_review','board_chair','national_chair','council','final_list','conditions') and v.submitted_at is not null and d.user_id=auth.uid() and e.state in ('requested','under_review','clarification_required','endorsed') and nimena_v2.sponsor_eligible(c.id,e.person_id,false)
 and (p_evidence is null or exists(select 1 from nimena_v2.evidence f where f.id=p_evidence and f.case_id=c.id and f.version=c.version and f.category in ('academic','professional','enrolment','employment','competency','sea_service','safety','portfolio','cpd') and f.scan_state='clean' and f.sha256 is not null)));
$function$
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
 where e.case_id=p_case and e.version=p_version and (e.scan_state<>'clean' or e.sha256 is null or e.verified_at is null or e.verified_by is null or a.outcome is distinct from 'accepted_for_test' or e.object_path is null or not exists(select 1 from storage.objects o where o.bucket_id='nimena-v2-evidence' and o.name=e.object_path)));
$function$
;
notify pgrst,'reload schema';