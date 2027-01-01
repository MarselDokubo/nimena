
-- Demo fixture provenance; never converts a user upload into a clean scan.
create table nimena_v2.generated_demo_files(
 object_path text primary key,case_id uuid not null references nimena_v2.cases(id),category text not null,created_by uuid not null references auth.users(id),created_at timestamptz not null default now()
);
alter table nimena_v2.generated_demo_files enable row level security;
revoke all on nimena_v2.generated_demo_files from public,anon,authenticated;
create function nimena_v2.register_generated_demo_file(p_case uuid,p_actor uuid,p_path text,p_category text) returns boolean language plpgsql security definer set search_path='' as $$
declare c nimena_v2.cases%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or not c.test_only or c.stage<>'draft' or c.discarded_at is not null or c.grade not in ('student','graduate','associate','corporate','fellow') or c.initiator_id<>p_actor or c.applicant_id is distinct from p_actor or not exists(select 1 from nimena_v2.test_access where user_id=p_actor and enabled) or not exists(select 1 from public.user_roles where user_id=p_actor and role='applicant' and revoked_at is null) or not exists(select 1 from auth.users where id=p_actor and email_confirmed_at is not null and not is_anonymous and (banned_until is null or banned_until<=now())) then return false;end if;
 if p_category not in ('passport','academic','enrolment','professional','employment','competency','sea_service','safety','portfolio','reference','cpd','other') or split_part(p_path,'/',1)<>p_actor::text or split_part(p_path,'/',2)<>c.id::text or split_part(p_path,'/',3)<>p_category or cardinality(string_to_array(p_path,'/'))<>4 or split_part(p_path,'/',4) !~ ('^[0-9a-f-]{36}_SYSTEM_DEMO[.]'||case when p_category='passport' then 'png' else 'pdf' end||'$') or not exists(select 1 from storage.objects where bucket_id='nimena-v2-evidence' and name=p_path) then return false;end if;
 insert into nimena_v2.generated_demo_files(object_path,case_id,category,created_by) values(p_path,p_case,p_category,p_actor) on conflict do nothing;
 return found;
end $$;
create function nimena_v2.is_generated_demo_evidence(p_id uuid) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from nimena_v2.evidence e join nimena_v2.generated_demo_files f on f.object_path=e.object_path and f.case_id=e.case_id and f.category=e.category join nimena_v2.cases c on c.id=e.case_id and c.test_only and c.grade in ('student','graduate','associate','corporate','fellow') and c.discarded_at is null where e.id=p_id and e.scan_state='pending');
$$;
-- Only the server-generated canonical content is served to reviewers, never the original object.
create function nimena_v2.demo_evidence_category(p_case uuid,p_version integer,p_office text,p_evidence uuid) returns text language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor();result text;
begin
 if p_office is null or p_office='sponsor' or not nimena_v2.can_review_case(p_case,p_version,p_office) then return null;end if;
 select category into result from nimena_v2.evidence where id=p_evidence and case_id=p_case and version=p_version and nimena_v2.is_generated_demo_evidence(id);
 return result;
end $$;
create function public.v2_register_generated_demo_file(p_case uuid,p_actor uuid,p_path text,p_category text) returns boolean language sql security invoker set search_path='' as $$select nimena_v2.register_generated_demo_file(p_case,p_actor,p_path,p_category)$$;
create function public.v2_demo_evidence_category(p_case uuid,p_version integer,p_office text,p_evidence uuid) returns text language sql stable security invoker set search_path='' as $$select nimena_v2.demo_evidence_category(p_case,p_version,p_office,p_evidence)$$;
revoke all on function nimena_v2.register_generated_demo_file(uuid,uuid,text,text),public.v2_register_generated_demo_file(uuid,uuid,text,text),nimena_v2.is_generated_demo_evidence(uuid),nimena_v2.demo_evidence_category(uuid,integer,text,uuid),public.v2_demo_evidence_category(uuid,integer,text,uuid) from public,anon,authenticated;
grant execute on function nimena_v2.register_generated_demo_file(uuid,uuid,text,text),public.v2_register_generated_demo_file(uuid,uuid,text,text) to service_role;
grant execute on function nimena_v2.demo_evidence_category(uuid,integer,text,uuid),public.v2_demo_evidence_category(uuid,integer,text,uuid) to authenticated;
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
 if not found or (not nimena_v2.is_generated_demo_evidence(e.id) and (e.scan_state<>'clean' or e.sha256 is null or e.verified_at is null or e.verified_by is null)) or not exists(select 1 from storage.objects where bucket_id='nimena-v2-evidence' and name=e.object_path) then raise exception 'Evidence unavailable'; end if;
 insert into nimena_v2.test_document_assessments(evidence_id,outcome,note,actor_id) values(e.id,p_outcome,btrim(p_note),actor)
 on conflict(evidence_id) do update set outcome=excluded.outcome,note=excluded.note,actor_id=excluded.actor_id,assessed_at=now();
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'secretariat','test_document_assessment','screening','screening',btrim(p_note),jsonb_build_object('evidence_id',e.id,'outcome',p_outcome,'controlled_test',true,'not_malware_verification',true,'system_generated_fixture',nimena_v2.is_generated_demo_evidence(e.id)));
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.can_delete_unsubmitted_object(p_path text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not nimena_v2.owns_storage_case(p_path,true) then return false; end if;
 return not exists(select 1 from nimena_v2.evidence where object_path=p_path) and not exists(select 1 from nimena_v2.generated_demo_files where object_path=p_path);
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
 'evidence',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'category',e.category,'name',split_part(e.object_path,'/',4),'scan_state',e.scan_state,'demo_fixture',nimena_v2.is_generated_demo_evidence(e.id),'verified_at',e.verified_at,'test_assessment',(select jsonb_build_object('outcome',a.outcome,'note',a.note,'assessed_at',a.assessed_at) from nimena_v2.test_document_assessments a where a.evidence_id=e.id)) order by e.category,e.id) from nimena_v2.evidence e where e.case_id=c.id and e.version=c.version),'[]'::jsonb),
 'collective_record',(select jsonb_build_object('meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'meeting_date',r.meeting_date,'evidence_reference',r.evidence_reference,'governance_reference',r.governance_reference,'participants',r.participants,'votes_for',r.votes_for,'votes_against',r.votes_against,'abstentions',r.abstentions,'recusals',r.recusals,'outcome',r.outcome,'conditions',r.conditions,'note',r.note,'recorded_at',r.recorded_at) from nimena_v2.collective_test_records r where r.case_id=c.id and r.version=c.version order by r.recorded_at desc,r.id desc limit 1),'council_record',(select jsonb_build_object('meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'meeting_date',r.meeting_date,'outcome',r.outcome,'conditions',r.conditions,'recorded_at',r.recorded_at) from nimena_v2.council_decisions r where r.case_id=c.id and r.version=c.version order by r.recorded_at desc,r.id desc limit 1),'final_list',(select jsonb_build_object('id',l.id,'reference',l.reference,'version',l.version,'approved_at',l.approved_at,'content_digest',l.content_digest,'items',(select jsonb_agg(jsonb_build_object('reference',cc.reference,'name',i.applicant_name,'grade',i.approved_grade,'route',i.approved_route,'resolution_reference',cd.resolution_reference,'conditions',cd.conditions) order by cc.reference) from nimena_v2.final_list_items i join nimena_v2.cases cc on cc.id=i.case_id join nimena_v2.council_decisions cd on cd.id=i.decision_id where i.list_id=l.id)) from nimena_v2.final_lists l join nimena_v2.final_list_items ii on ii.list_id=l.id where ii.case_id=c.id and ii.case_version=c.version and p_office in ('council','council_chair') and not exists(select 1 from nimena_v2.final_list_items i where i.list_id=l.id and not nimena_v2.can_review_case(i.case_id,i.case_version,p_office)) order by l.version desc limit 1),'recognition',(select jsonb_build_object('status',r.status,'event_date',r.event_date,'event_reference',r.event_reference,'note',r.note) from nimena_v2.recognition_records r where r.case_id=c.id and r.version=c.version order by r.recorded_at desc,r.id desc limit 1),'nominee_account_status',case when c.grade='honorary' then case when c.applicant_id is not null then 'accepted' when exists(select 1 from nimena_v2.honorary_account_requests r where r.case_id=c.id and r.version=c.version and r.accepted_at is null and r.requested_at>now()-interval '7 days') then 'awaiting_consent' else 'not_linked' end else null end,'test_finance_ready',exists(select 1 from nimena_v2.clearances f where f.case_id=c.id and f.version=c.version and f.kind='final_finance' and f.revoked_at is null and (f.valid_until is null or f.valid_until>now()) and f.details @> '{"controlled_test":true,"no_enabled_tariff":true}'::jsonb),'test_screening_ready',nimena_v2.test_evidence_complete(c.id,c.version),'history',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'office',x.office,'action',x.action,'stage',x.to_stage,'note',x.note,'created_at',x.created_at) order by x.id) from nimena_v2.events x where x.case_id=c.id),'[]'::jsonb)) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version left join auth.users u on u.id=c.applicant_id where c.id=p_case;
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
 where e.case_id=p_case and e.version=p_version and ((not nimena_v2.is_generated_demo_evidence(e.id) and (e.scan_state<>'clean' or e.sha256 is null or e.verified_at is null or e.verified_by is null)) or a.outcome is distinct from 'accepted_for_test' or e.object_path is null or not exists(select 1 from storage.objects o where o.bucket_id='nimena-v2-evidence' and o.name=e.object_path)));
$function$
;
notify pgrst,'reload schema';