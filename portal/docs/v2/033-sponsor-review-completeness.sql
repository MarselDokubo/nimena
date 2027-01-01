-- Add limited Fellowship record visibility for assigned MFA sponsors.
-- No private references/contact details are added to the sponsor read model.
create or replace function nimena_v2.sponsor_can_read(p_case uuid,p_version integer,p_evidence uuid default null) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((auth.jwt()->>'aal')='aal2',false) and exists(select 1 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version join nimena_v2.endorsements e on e.case_id=c.id and e.version=c.version join nimena_v2.directory d on d.person_id=e.person_id
 where c.id=p_case and c.version=p_version and c.stage in ('submitted','screening','committee_review','committee_chair','board_review','board_chair','national_chair','council','final_list','conditions') and v.submitted_at is not null and d.user_id=auth.uid() and e.state in ('requested','under_review','clarification_required','endorsed') and nimena_v2.sponsor_eligible(c.id,e.person_id,false)
 and (p_evidence is null or exists(select 1 from nimena_v2.evidence f where f.id=p_evidence and f.case_id=c.id and f.version=c.version and f.category in ('academic','professional','enrolment','employment','competency','sea_service','safety','portfolio','cpd') and f.scan_state<>'rejected')));
$$;
revoke all on function nimena_v2.sponsor_can_read(uuid,integer,uuid) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION nimena_v2.sponsor_detail(p_case uuid, p_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); result jsonb;
begin
 if not nimena_v2.sponsor_can_read(p_case,p_version,null) then raise exception 'Current assigned sponsor with MFA required';end if;
 select jsonb_build_object('id',c.id,'version',c.version,'reference',c.reference,'grade',c.grade,'route',c.route,'stage',c.stage,'name',v.snapshot->>'full_name','qualifications',v.snapshot->'qualification_records','experience',v.snapshot->'experience_records','contributions',v.snapshot->>'contributions','fellowship_records',case when c.grade='fellow' then jsonb_build_object('track',v.snapshot->'fellowship_records'->>'track','corporate_years',v.snapshot->'fellowship_records'->>'corporate_years','associate_years',v.snapshot->'fellowship_records'->>'associate_years','postqualification_years',v.snapshot->'fellowship_records'->>'postqualification_years','cv_education',v.snapshot->'fellowship_records'->>'cv_education','cv_experience',v.snapshot->'fellowship_records'->>'cv_experience','cv_achievements',v.snapshot->'fellowship_records'->>'cv_achievements','cv_service',v.snapshot->'fellowship_records'->>'cv_service','institutional_contribution',v.snapshot->'fellowship_records'->>'institutional_contribution','professional_contribution',v.snapshot->'fellowship_records'->>'professional_contribution','publications',coalesce((select jsonb_agg(jsonb_build_object('title',x->>'title','authors',x->>'authors','outlet',x->>'outlet','date',x->>'date')) from jsonb_array_elements(case when jsonb_typeof(v.snapshot->'fellowship_records'->'publications')='array' then v.snapshot->'fellowship_records'->'publications' else '[]'::jsonb end) x),'[]'::jsonb),'agms',coalesce((select jsonb_agg(jsonb_build_object('event',x->>'event','date',x->>'date')) from jsonb_array_elements(case when jsonb_typeof(v.snapshot->'fellowship_records'->'agms')='array' then v.snapshot->'fellowship_records'->'agms' else '[]'::jsonb end) x),'[]'::jsonb)) else null end,'request_id',e.id,'state',e.state,'messages',coalesce((select jsonb_agg(jsonb_build_object('direction',m.direction,'message',m.message,'created_at',m.created_at) order by m.created_at,m.id) from nimena_v2.sponsor_messages m where m.endorsement_id=e.id),'[]'::jsonb),'evidence',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'category',f.category,'name',split_part(f.object_path,'/',4),'scan_state',f.scan_state) order by f.id) from nimena_v2.evidence f where f.case_id=c.id and f.version=c.version and nimena_v2.sponsor_can_read(c.id,c.version,f.id)),'[]'::jsonb)) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version join nimena_v2.endorsements e on e.case_id=c.id and e.version=c.version join nimena_v2.directory d on d.person_id=e.person_id and d.user_id=actor where c.id=p_case and e.state in ('requested','under_review','clarification_required','endorsed');
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note) select id,version,actor,'sponsor','sponsor_view',stage,stage,'Assigned sponsor viewed limited current application information.' from nimena_v2.cases where id=p_case;
 return result;
end $function$
;

notify pgrst,'reload schema';
