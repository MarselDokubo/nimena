create or replace function nimena_v2.draft_submit_api(p_case uuid,p_version integer,p_declaration text) returns text language plpgsql security definer set search_path='' as $$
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
 if not exists(select 1 from storage.objects o where o.bucket_id='nimena-v2-evidence' and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=c.id::text and split_part(o.name,'/',3)='passport' and split_part(o.name,'/',4) ~ '[.](jpg|png)$' and o.metadata->>'mimetype' in ('image/jpeg','image/png')) then raise exception 'Passport photograph required'; end if;
 if not exists(select 1 from storage.objects o where o.bucket_id='nimena-v2-evidence' and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=c.id::text and (c.route<>'GM1' or split_part(o.name,'/',3)='academic') and split_part(o.name,'/',3) in ('academic','enrolment','professional','employment','competency','sea_service','safety','portfolio','reference','cpd','other')) then raise exception 'Required supporting documents missing'; end if;
 insert into nimena_v2.evidence(case_id,version,category,object_path,scan_state)
 select c.id,c.version,split_part(o.name,'/',3),o.name,'pending' from storage.objects o where o.bucket_id='nimena-v2-evidence' and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=c.id::text and split_part(o.name,'/',3) in ('passport','academic','enrolment','professional','employment','competency','sea_service','safety','portfolio','reference','cpd','other');
 if c.test_only and c.grade='graduate' and c.route='GM1' then
 if not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Applicant role required'; end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and timing='initial' and enabled) then raise exception 'Initial payment clearance required'; end if;
 if exists(select 1 from unnest(array['full_name','telephone','qualifications','experience']) k where length(btrim(coalesce(v.snapshot->>k,'')))=0) then raise exception 'Complete required fields'; end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details)
 values(c.id,c.version,'intake',actor,'Controlled GM1 structural test only',jsonb_build_object('test_only',true,'structural_validation',true)),(c.id,c.version,'initial_finance',actor,'Controlled GM1 test; no real payment or tariff waiver',jsonb_build_object('test_only',true,'no_enabled_initial_tariff',true))
 on conflict(case_id,version,kind) do nothing;
 end if;
 return nimena_v2.submit_draft(p_case,p_version,p_declaration);
end $$;
revoke all on function nimena_v2.draft_submit_api(uuid,integer,text) from public,anon;