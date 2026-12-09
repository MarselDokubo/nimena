create or replace function nimena_v2.can_review_case(p_case uuid,p_version integer,p_office text) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((auth.jwt()->>'aal')='aal2',false) and exists(
 select 1 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version
 join nimena_v2.assignments a on a.case_id=c.id and a.user_id=auth.uid() and a.revoked_at is null
 join nimena_v2.appointments ap on ap.user_id=a.user_id and ap.office=a.office and ap.revoked_at is null and ap.starts_at<=now() and (ap.ends_at is null or ap.ends_at>now())
 join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled
 join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())
 where c.id=p_case and c.version=p_version and c.test_only and c.discarded_at is null and v.submitted_at is not null and c.applicant_id is distinct from a.user_id and c.initiator_id<>a.user_id
 and (p_office is null or a.office=p_office)
 and (a.office='secretariat' or (a.office in ('committee','committee_chair') and c.grade in ('student','graduate','associate','corporate')) or (a.office in ('board','board_chair') and c.grade in ('fellow','honorary')) or a.office in ('national_chair','council','council_chair'))
 and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=a.user_id)
 );
$$;
revoke all on function nimena_v2.can_review_case(uuid,integer,text) from public,anon,authenticated;
create or replace function nimena_v2.review_detail(p_case uuid,p_version integer,p_office text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); result jsonb;
begin
 if p_office is null or not nimena_v2.can_review_case(p_case,p_version,p_office) then raise exception 'Authorized assigned reviewer with MFA required'; end if;
 select jsonb_build_object('id',c.id,'reference',c.reference,'grade',c.grade,'route',c.route,'stage',c.stage,'version',c.version,'submitted_at',v.submitted_at,'declaration',v.declaration,'email',u.email,'snapshot',v.snapshot,
 'evidence',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'category',e.category,'name',split_part(e.object_path,'/',4),'scan_state',e.scan_state,'verified_at',e.verified_at) order by e.category,e.id) from nimena_v2.evidence e where e.case_id=c.id and e.version=c.version),'[]'::jsonb),
 'history',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'office',x.office,'action',x.action,'stage',x.to_stage,'note',x.note,'created_at',x.created_at) order by x.id) from nimena_v2.events x where x.case_id=c.id),'[]'::jsonb)) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version left join auth.users u on u.id=c.applicant_id where c.id=p_case;
 return result;
end $$;
revoke all on function nimena_v2.review_detail(uuid,integer,text) from public,anon,authenticated;
grant execute on function nimena_v2.review_detail(uuid,integer,text) to authenticated;
create or replace function public.v2_review_detail(p_case uuid,p_version integer,p_office text) returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.review_detail(p_case,p_version,p_office) $$;
revoke all on function public.v2_review_detail(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.v2_review_detail(uuid,integer,text) to authenticated;
create or replace function nimena_v2.review_evidence_path(p_case uuid,p_version integer,p_office text,p_evidence uuid) returns text language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); result text;
begin
 if p_office is null or not nimena_v2.can_review_case(p_case,p_version,p_office) then raise exception 'Authorized assigned reviewer with MFA required'; end if;
 select object_path into result from nimena_v2.evidence where id=p_evidence and case_id=p_case and version=p_version and scan_state in ('pending','clean');
 return result;
end $$;
revoke all on function nimena_v2.review_evidence_path(uuid,integer,text,uuid) from public,anon,authenticated;
grant execute on function nimena_v2.review_evidence_path(uuid,integer,text,uuid) to authenticated;
create or replace function public.v2_review_evidence_path(p_case uuid,p_version integer,p_office text,p_evidence uuid) returns text language sql stable security invoker set search_path='' as $$ select nimena_v2.review_evidence_path(p_case,p_version,p_office,p_evidence) $$;
revoke all on function public.v2_review_evidence_path(uuid,integer,text,uuid) from public,anon,authenticated;
grant execute on function public.v2_review_evidence_path(uuid,integer,text,uuid) to authenticated;
create or replace function nimena_v2.can_read_review_object(p_path text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from nimena_v2.evidence e where e.object_path=p_path and e.scan_state in ('pending','clean') and nimena_v2.can_review_case(e.case_id,e.version,null));
$$;
revoke all on function nimena_v2.can_read_review_object(text) from public,anon,authenticated;
grant execute on function nimena_v2.can_read_review_object(text) to authenticated;
create policy v2_assigned_reviewer_read on storage.objects for select to authenticated using(bucket_id='nimena-v2-evidence' and nimena_v2.can_read_review_object(name));
notify pgrst,'reload schema';