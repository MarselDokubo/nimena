create table nimena_v2.excluded_draft_files(case_id uuid not null references nimena_v2.cases(id),object_path text not null,excluded_at timestamptz not null default now(),primary key(case_id,object_path));
alter table nimena_v2.excluded_draft_files enable row level security;
revoke all on nimena_v2.excluded_draft_files from public,anon,authenticated;
create function nimena_v2.open_correction(p_case uuid,p_version integer) returns integer language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; v nimena_v2.versions%rowtype; n integer;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.initiator_id<>actor or c.applicant_id is distinct from actor or c.stage<>'awaiting_information' or c.version<>p_version or not c.test_only or c.discarded_at is not null or c.intake<>'application' or not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Owned returned application required'; end if;
 if not exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and office='secretariat' and action='request_information' and to_stage='awaiting_information') then raise exception 'Secretariat correction request required'; end if;
 select * into strict v from nimena_v2.versions where case_id=c.id and version=c.version and submitted_at is not null;
 n:=c.version+1;
 insert into nimena_v2.versions(case_id,version,snapshot) values(c.id,n,jsonb_set(v.snapshot,'{completed_sections}','["grade"]'::jsonb,true));
 update nimena_v2.clearances set revoked_at=now() where case_id=c.id and version=c.version and revoked_at is null;
 update nimena_v2.cases set stage='draft',version=n where id=c.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note) values(c.id,n,actor,'initiator','open_correction','awaiting_information','draft','New correction version created; prior submitted version retained. Reconfirm all sections and declaration.');
 return n;
end $$;
create function nimena_v2.owner_case_files(p_case uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case and initiator_id=actor and test_only and discarded_at is null;
 if not found or not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Owned application required'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('category',split_part(o.name,'/',3),'name',split_part(o.name,'/',4),'size',coalesce((o.metadata->>'size')::bigint,0)) order by o.name)
 from storage.objects o where o.bucket_id='nimena-v2-evidence' and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=c.id::text and cardinality(string_to_array(o.name,'/'))=4
 and ((c.stage='draft' and not exists(select 1 from nimena_v2.excluded_draft_files f where f.case_id=c.id and f.object_path=o.name)) or (c.stage<>'draft' and exists(select 1 from nimena_v2.evidence e where e.case_id=c.id and e.version=c.version and e.object_path=o.name)))),'[]'::jsonb);
end $$;
create function nimena_v2.exclude_draft_file(p_case uuid,p_category text,p_name text) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; path text;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.initiator_id<>actor or c.stage<>'draft' or not c.test_only or c.discarded_at is not null or not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Editable owned draft required'; end if;
 path:=actor::text||'/'||p_case::text||'/'||p_category||'/'||p_name;
 if not nimena_v2.owns_storage_case(path,true) or not exists(select 1 from storage.objects where bucket_id='nimena-v2-evidence' and name=path) then raise exception 'File unavailable'; end if;
 insert into nimena_v2.excluded_draft_files(case_id,object_path) values(c.id,path) on conflict do nothing;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note) values(c.id,c.version,actor,'initiator','exclude_draft_file','draft','draft','File excluded from current draft; prior versions preserved.');
end $$;
create function nimena_v2.can_delete_unsubmitted_object(p_path text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if not nimena_v2.owns_storage_case(p_path,true) then return false; end if;
 return not exists(select 1 from nimena_v2.evidence where object_path=p_path);
end $$;
revoke all on function nimena_v2.can_delete_unsubmitted_object(text) from public,anon,authenticated;
grant execute on function nimena_v2.can_delete_unsubmitted_object(text) to authenticated;
drop policy v2_case_delete on storage.objects;
create policy v2_case_delete on storage.objects for delete to authenticated using(bucket_id='nimena-v2-evidence' and nimena_v2.can_delete_unsubmitted_object(name));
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
 if jsonb_typeof(v.snapshot->'qualification_records') is distinct from 'array' or jsonb_array_length(v.snapshot->'qualification_records')=0 then raise exception 'Qualification records required'; end if;
 if jsonb_typeof(v.snapshot->'experience_records') is distinct from 'array' then raise exception 'Complete experience section'; end if;
 if not exists(select 1 from storage.objects o where o.bucket_id='nimena-v2-evidence' and not exists(select 1 from nimena_v2.excluded_draft_files f where f.case_id=c.id and f.object_path=o.name) and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=c.id::text and split_part(o.name,'/',3)='passport' and split_part(o.name,'/',4) ~ '[.](jpg|png)$' and o.metadata->>'mimetype' in ('image/jpeg','image/png')) then raise exception 'Passport photograph required'; end if;
 if not exists(select 1 from storage.objects o where o.bucket_id='nimena-v2-evidence' and not exists(select 1 from nimena_v2.excluded_draft_files f where f.case_id=c.id and f.object_path=o.name) and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=c.id::text and (c.route<>'GM1' or split_part(o.name,'/',3)='academic') and split_part(o.name,'/',3) in ('academic','enrolment','professional','employment','competency','sea_service','safety','portfolio','reference','cpd','other')) then raise exception 'Required supporting documents missing'; end if;
 insert into nimena_v2.evidence(case_id,version,category,object_path,scan_state)
 select c.id,c.version,split_part(o.name,'/',3),o.name,'pending' from storage.objects o where o.bucket_id='nimena-v2-evidence' and not exists(select 1 from nimena_v2.excluded_draft_files f where f.case_id=c.id and f.object_path=o.name) and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=c.id::text and split_part(o.name,'/',3) in ('passport','academic','enrolment','professional','employment','competency','sea_service','safety','portfolio','reference','cpd','other');
 if c.test_only and c.grade='graduate' and c.route='GM1' then
 if not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Applicant role required'; end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and timing='initial' and enabled) then raise exception 'Initial payment clearance required'; end if;
 if exists(select 1 from unnest(array['full_name','telephone','qualifications','experience']) k where length(btrim(coalesce(v.snapshot->>k,'')))=0) then raise exception 'Complete required fields'; end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details)
 values(c.id,c.version,'intake',actor,'Controlled GM1 structural test only',jsonb_build_object('test_only',true,'structural_validation',true)),(c.id,c.version,'initial_finance',actor,'Controlled GM1 test; no real payment or tariff waiver',jsonb_build_object('test_only',true,'no_enabled_initial_tariff',true))
 on conflict(case_id,version,kind) do nothing;
 end if;
 return nimena_v2.submit_draft(p_case,p_version,p_declaration);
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
 (select c.id,c.reference,c.grade,c.route,c.stage,c.version,c.created_at,v.snapshot,(select e.note from nimena_v2.events e where e.case_id=c.id and e.action='request_information' order by e.id desc limit 1) as information_request,exists(select 1 from nimena_v2.versions previous where previous.case_id=c.id and previous.submitted_at is not null) as previously_submitted from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version where c.initiator_id=u and c.discarded_at is null order by c.created_at desc limit 100) x;
 assigned:='[]'::jsonb;
 if (auth.jwt()->>'aal')='aal2' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.reference),'[]'::jsonb) into assigned from
 (select c.id,c.reference,c.grade,c.route,c.stage,c.version,a.office,case when nimena_v2.can_review_case(c.id,c.version,a.office) then v.snapshot->>'full_name' else null end as applicant_name,case when nimena_v2.can_review_case(c.id,c.version,a.office) then v.submitted_at else null end as submitted_at from nimena_v2.assignments a join nimena_v2.cases c on c.id=a.case_id join nimena_v2.versions v on v.case_id=c.id and v.version=c.version join nimena_v2.appointments ap on ap.user_id=a.user_id and ap.office=a.office where a.user_id=u and a.revoked_at is null and c.discarded_at is null and c.initiator_id<>u and c.applicant_id is distinct from u and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=u) and ap.revoked_at is null and ap.starts_at<=now() and (ap.ends_at is null or ap.ends_at>now()) and (a.office not in ('committee','committee_chair','board','board_chair') or (a.office in ('committee','committee_chair') and c.grade in ('student','graduate','associate','corporate')) or (a.office in ('board','board_chair') and c.grade in ('fellow','honorary'))) order by c.reference limit 200) x;
 end if;
 return jsonb_build_object('offices',offices,'own_cases',own_cases,'assigned',assigned);
end $function$
;
create function public.v2_open_correction(p_case uuid,p_version integer) returns integer language sql security invoker set search_path='' as $$ select nimena_v2.open_correction(p_case,p_version) $$;
create function public.v2_owner_case_files(p_case uuid) returns jsonb language sql security invoker set search_path='' as $$ select nimena_v2.owner_case_files(p_case) $$;
create function public.v2_exclude_draft_file(p_case uuid,p_category text,p_name text) returns void language sql security invoker set search_path='' as $$ select nimena_v2.exclude_draft_file(p_case,p_category,p_name) $$;
revoke all on function nimena_v2.open_correction(uuid,integer),nimena_v2.owner_case_files(uuid),nimena_v2.exclude_draft_file(uuid,text,text),public.v2_open_correction(uuid,integer),public.v2_owner_case_files(uuid),public.v2_exclude_draft_file(uuid,text,text) from public,anon,authenticated;
grant execute on function nimena_v2.open_correction(uuid,integer),nimena_v2.owner_case_files(uuid),nimena_v2.exclude_draft_file(uuid,text,text),public.v2_open_correction(uuid,integer),public.v2_owner_case_files(uuid),public.v2_exclude_draft_file(uuid,text,text) to authenticated;
notify pgrst,'reload schema';