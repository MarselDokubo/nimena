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
 'test_screening_ready',nimena_v2.test_evidence_complete(c.id,c.version),'history',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'office',x.office,'action',x.action,'stage',x.to_stage,'note',x.note,'created_at',x.created_at) order by x.id) from nimena_v2.events x where x.case_id=c.id),'[]'::jsonb)) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version left join auth.users u on u.id=c.applicant_id where c.id=p_case;
 return result;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.dashboard()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=nimena_v2.verified_actor(); offices jsonb; own_cases jsonb; assigned jsonb;
begin
 select coalesce(jsonb_agg(office order by office),'[]'::jsonb) into offices from nimena_v2.appointments where user_id=u and revoked_at is null and starts_at<=now() and (ends_at is null or ends_at>now());
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) into own_cases from
 (select c.id,c.reference,c.grade,c.route,c.stage,c.version,c.created_at,v.snapshot,(select e.note from nimena_v2.events e where e.case_id=c.id and e.version=c.version and e.action='request_information' order by e.id desc limit 1) as information_request from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version where c.initiator_id=u and c.discarded_at is null order by c.created_at desc limit 100) x;
 assigned:='[]'::jsonb;
 if (auth.jwt()->>'aal')='aal2' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.reference),'[]'::jsonb) into assigned from
 (select c.id,c.reference,c.grade,c.route,c.stage,c.version,a.office,case when nimena_v2.can_review_case(c.id,c.version,a.office) then v.snapshot->>'full_name' else null end as applicant_name,case when nimena_v2.can_review_case(c.id,c.version,a.office) then v.submitted_at else null end as submitted_at from nimena_v2.assignments a join nimena_v2.cases c on c.id=a.case_id join nimena_v2.versions v on v.case_id=c.id and v.version=c.version join nimena_v2.appointments ap on ap.user_id=a.user_id and ap.office=a.office where a.user_id=u and a.revoked_at is null and c.discarded_at is null and c.initiator_id<>u and c.applicant_id is distinct from u and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=u) and ap.revoked_at is null and ap.starts_at<=now() and (ap.ends_at is null or ap.ends_at>now()) and (a.office not in ('committee','committee_chair','board','board_chair') or (a.office in ('committee','committee_chair') and c.grade in ('student','graduate','associate','corporate')) or (a.office in ('board','board_chair') and c.grade in ('fellow','honorary'))) order by c.reference limit 200) x;
 end if;
 return jsonb_build_object('offices',offices,'own_cases',own_cases,'assigned',assigned);
end $function$
;
notify pgrst,'reload schema';