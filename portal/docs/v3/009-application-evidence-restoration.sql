-- Staged upgrade: private case-scoped evidence; no production activation.
-- Apply as a transaction after review and storage/API regression tests.
begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('nimena-v3-evidence','nimena-v3-evidence',false,3145728,array['application/pdf','image/jpeg','image/png']);
-- Excluded files remain in private storage for historical submissions.
create table nimena_v3_config.draft_evidence_exclusions(
 case_id uuid not null references nimena_v3_config.intake_cases(id),
 storage_path text not null,excluded_by uuid not null references auth.users(id),
 excluded_at timestamptz not null default now(),primary key(case_id,storage_path));
alter table nimena_v3_config.draft_evidence_exclusions enable row level security;
revoke all on nimena_v3_config.draft_evidence_exclusions from public,anon,authenticated,service_role;
create function nimena_v3_config.v3_evidence_access(p_name text,p_action text)
returns boolean language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); a text[]; c nimena_v3_config.intake_cases%rowtype; n integer;
begin
 if u is null or p_action not in ('read','insert','delete') or not exists (
 select 1 from nimena_v3_config.actors a join auth.users x on x.id=a.user_id
 where a.user_id=u and a.enabled and a.role in ('applicant','nominator')
 and x.email_confirmed_at is not null and not coalesce(x.is_anonymous,false)
 and (x.banned_until is null or x.banned_until<now())) then return false; end if;
 a:=string_to_array(p_name,'/');
 if cardinality(a)<>4 or a[1]<>u::text or a[2]!~'^[0-9a-f-]{36}$'
 or a[4]!~'^[0-9a-f-]{36}_[A-Za-z0-9_-]{1,90}\.(pdf|jpg|png)$' then return false; end if;
 if p_action='read' then
 select * into c from nimena_v3_config.intake_cases where id=a[2]::uuid and owner_id=u;
 else
 select * into c from nimena_v3_config.intake_cases where id=a[2]::uuid and owner_id=u and state='draft' for update;
 end if;
 if not found then return false;end if;
 if a[3]='passport' then
 if c.grade='honorary' or a[4]!~'\.(jpg|png)$' then return false;end if;
 elsif not exists(select 1 from nimena_v3_config.route_fields f where f.route_code=c.route_code and f.rule_version=c.rule_version and f.field_key=a[3]) then return false;
 end if;
 if p_action='delete' and exists(select 1 from nimena_v3_config.evidence_items e where e.case_id=c.id and e.metadata->>'storage_path'=p_name) then return false;end if;
 if p_action='insert' then
 if (select count(*) from storage.objects o where o.bucket_id='nimena-v3-evidence' and split_part(o.name,'/',1)=u::text and split_part(o.name,'/',2)=c.id::text)>=100 then return false;end if;
 select count(*) into n from storage.objects o where o.bucket_id='nimena-v3-evidence'
 and split_part(o.name,'/',1)=u::text and split_part(o.name,'/',2)=c.id::text
 and not exists(select 1 from nimena_v3_config.draft_evidence_exclusions x where x.case_id=c.id and x.storage_path=o.name)
 and case when a[3]='passport' then split_part(o.name,'/',3)='passport' else split_part(o.name,'/',3)<>'passport' end;
 if n>=(case when a[3]='passport' then 1 else 20 end) then return false;end if;
 end if;
 return true;
exception when invalid_text_representation then return false;
end$$;
revoke all on function nimena_v3_config.v3_evidence_access(text,text) from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.v3_evidence_access(text,text) to authenticated;
-- Existing V3 exclusion remains intact for every legacy bucket. New bucket gets case-level policies.
alter policy v3_identity_excluded on storage.objects to authenticated
using ((bucket_id='nimena-v3-evidence' and (select nimena_v3_config.is_v3_identity())) or
(bucket_id<>'nimena-v3-evidence' and not (select nimena_v3_config.is_v3_identity())))
with check ((bucket_id='nimena-v3-evidence' and (select nimena_v3_config.is_v3_identity())) or
(bucket_id<>'nimena-v3-evidence' and not (select nimena_v3_config.is_v3_identity())));
create policy v3_case_evidence_read on storage.objects for select to authenticated
using (bucket_id='nimena-v3-evidence' and nimena_v3_config.v3_evidence_access(name,'read'));
create policy v3_case_evidence_insert on storage.objects for insert to authenticated
with check (bucket_id='nimena-v3-evidence' and nimena_v3_config.v3_evidence_access(name,'insert'));
create policy v3_case_evidence_delete on storage.objects for delete to authenticated
using (bucket_id='nimena-v3-evidence' and nimena_v3_config.v3_evidence_access(name,'delete'));
-- No UPDATE policy: uploaded objects are immutable. Reviewers have no direct quarantine access.
create function nimena_v3_config.v3_list_case_files(p_case uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c nimena_v3_config.intake_cases%rowtype;
begin
 select * into c from nimena_v3_config.intake_cases where id=p_case and owner_id=u;
 if not found or not exists(select 1 from nimena_v3_config.actors a join auth.users x on x.id=a.user_id
 where a.user_id=u and a.enabled and a.role in ('applicant','nominator') and x.email_confirmed_at is not null
 and not coalesce(x.is_anonymous,false) and (x.banned_until is null or x.banned_until<now())) then
 raise exception 'Case unavailable' using errcode='42501';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('criterion',split_part(o.name,'/',3),'name',split_part(o.name,'/',4),
 'size',coalesce(o.metadata->>'size','0')::bigint) order by o.created_at,o.id)
 from storage.objects o where o.bucket_id='nimena-v3-evidence' and split_part(o.name,'/',1)=u::text and split_part(o.name,'/',2)=p_case::text and not exists(select 1 from nimena_v3_config.draft_evidence_exclusions x where x.case_id=p_case and x.storage_path=o.name)),'[]'::jsonb);
end$$;
revoke all on function nimena_v3_config.v3_list_case_files(uuid) from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.v3_list_case_files(uuid) to authenticated;
create function public.v3_case_files(p_case uuid) returns jsonb language sql security invoker set search_path=''
as $$select nimena_v3_config.v3_list_case_files(p_case)$$;
revoke all on function public.v3_case_files(uuid) from public,anon,authenticated,service_role;
grant execute on function public.v3_case_files(uuid) to authenticated;
-- The case lock used by writes serializes final inventory capture with draft upload/deletion.
create function nimena_v3_config.v3_snapshot_evidence() returns trigger language plpgsql security definer set search_path='' as $$
declare c nimena_v3_config.intake_cases%rowtype; o record; eid uuid;
begin
 if new.content->>'state' is distinct from 'test_ready' then return new;end if;
 select * into strict c from nimena_v3_config.intake_cases where id=new.case_id and revision=new.revision;
 for o in select * from storage.objects s where s.bucket_id='nimena-v3-evidence'
 and split_part(s.name,'/',1)=c.owner_id::text and split_part(s.name,'/',2)=c.id::text and not exists(select 1 from nimena_v3_config.draft_evidence_exclusions x where x.case_id=c.id and x.storage_path=s.name) loop
 insert into nimena_v3_config.evidence_items(case_id,case_revision,criterion,metadata,created_by)
 values(c.id,c.revision,split_part(o.name,'/',3),jsonb_build_object(
 'reference',split_part(o.name,'/',4),'original_filename',substring(split_part(o.name,'/',4) from 38),
 'provenance','Applicant upload','classification','confidential','storage_object_id',o.id,
 'storage_path',o.name,'upload_version',new.revision,'scan_state','pending'),c.owner_id) returning id into eid;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(c.owner_id,'uploaded_evidence_snapshot',eid);
 end loop;
 return new;
end$$;
revoke all on function nimena_v3_config.v3_snapshot_evidence() from public,anon,authenticated,service_role;
create trigger v3_snapshot_evidence after insert on nimena_v3_config.intake_snapshots
for each row execute function nimena_v3_config.v3_snapshot_evidence();
-- Removing a document from a draft never deletes a previous submission.
create function nimena_v3_config.v3_exclude_file(p_case uuid,p_path text) returns boolean
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c nimena_v3_config.intake_cases%rowtype;
begin
 select * into c from nimena_v3_config.intake_cases where id=p_case and owner_id=u and state='draft' for update;
 if not found or not nimena_v3_config.v3_evidence_access(p_path,'read') or split_part(p_path,'/',2)<>p_case::text
 or not exists(select 1 from storage.objects o where o.bucket_id='nimena-v3-evidence' and o.name=p_path) then return false;end if;
 insert into nimena_v3_config.draft_evidence_exclusions(case_id,storage_path,excluded_by) values(p_case,p_path,u) on conflict do nothing;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'draft_evidence_excluded',p_case);
 return true;
end$$;
revoke all on function nimena_v3_config.v3_exclude_file(uuid,text) from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.v3_exclude_file(uuid,text) to authenticated;
create function public.v3_exclude_file(p_case uuid,p_path text) returns boolean language sql security invoker set search_path=''
as $$select nimena_v3_config.v3_exclude_file(p_case,p_path)$$;
revoke all on function public.v3_exclude_file(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.v3_exclude_file(uuid,text) to authenticated;
-- A new upload is not a verified credential; no reviewer/API acceptance until a trusted scanner is integrated.
create function nimena_v3_config.v3_require_clean_evidence() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.status='verified_accepted' and exists(select 1 from nimena_v3_config.evidence_items e
 where e.id=new.evidence_id and e.metadata?'storage_object_id' and e.metadata->>'scan_state' is distinct from 'clean') then
 raise exception 'Uploaded evidence remains quarantined pending trusted malware scanning';end if;
 return new;
end$$;
revoke all on function nimena_v3_config.v3_require_clean_evidence() from public,anon,authenticated,service_role;
create trigger v3_uploaded_evidence_scan_gate before insert or update on nimena_v3_config.evidence_findings
for each row execute function nimena_v3_config.v3_require_clean_evidence();
commit;
