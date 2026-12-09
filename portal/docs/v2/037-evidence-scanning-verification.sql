
-- Honorary evidence scanning and independent authenticity checks. Service-only scan writes.
create table nimena_v2.evidence_scan_audit(
 id bigint generated always as identity primary key,
 evidence_id uuid not null references nimena_v2.evidence(id),
 actor_id uuid not null references auth.users(id),
 digest text not null check(digest ~ '^[a-f0-9]{64}$'),
 verdict text not null check(verdict in ('clean','rejected')),
 engine text not null,
 scanned_at timestamptz not null default now()
);
alter table nimena_v2.evidence_scan_audit enable row level security;
revoke all on nimena_v2.evidence_scan_audit from public,anon,authenticated;
create function nimena_v2.honorary_scan_target(p_case uuid,p_version integer,p_evidence uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); e nimena_v2.evidence%rowtype;
begin
 if not nimena_v2.can_review_case(p_case,p_version,'secretariat') or not nimena_v2.honorary_staff(actor,'secretariat') then raise exception 'Assigned Secretariat MFA required';end if;
 select e1.* into e from nimena_v2.evidence e1 join nimena_v2.cases c on c.id=e1.case_id and c.version=e1.version where e1.id=p_evidence and c.id=p_case and c.version=p_version and c.grade='honorary' and c.stage='screening' and c.test_only and e1.scan_state='pending' and e1.object_path is not null;
 if not found then raise exception 'Pending Honorary evidence required';end if;
 return jsonb_build_object('path',e.object_path,'actor',actor);
end $$;
create function nimena_v2.honorary_record_scan(p_case uuid,p_version integer,p_evidence uuid,p_actor uuid,p_path text,p_digest text,p_verdict text,p_engine text) returns boolean language plpgsql security definer set search_path='' as $$
declare c nimena_v2.cases%rowtype; e nimena_v2.evidence%rowtype;
begin
 if p_digest is null or p_digest !~ '^[a-f0-9]{64}$' or p_verdict is null or p_verdict not in ('clean','rejected') or length(btrim(coalesce(p_engine,''))) not between 3 and 200 then raise exception 'Valid trusted scanner result required';end if;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.grade<>'honorary' or c.stage<>'screening' or not c.test_only or c.discarded_at is not null or not nimena_v2.honorary_staff(p_actor,'secretariat') or p_actor=c.initiator_id or exists(select 1 from nimena_v2.recusal where case_id=c.id and actor_id=p_actor) or not exists(select 1 from nimena_v2.assignments where case_id=c.id and office='secretariat' and user_id=p_actor and revoked_at is null) then raise exception 'Current assigned Secretariat scanner request required';end if;
 select * into e from nimena_v2.evidence where id=p_evidence and case_id=c.id and version=c.version for update;
 if not found or e.scan_state<>'pending' or e.object_path is distinct from p_path or not exists(select 1 from storage.objects where bucket_id='nimena-v2-evidence' and name=p_path) then raise exception 'Pending immutable evidence required';end if;
 update nimena_v2.evidence set scan_state=p_verdict,sha256=p_digest where id=e.id;
 insert into nimena_v2.evidence_scan_audit(evidence_id,actor_id,digest,verdict,engine) values(e.id,p_actor,p_digest,p_verdict,btrim(p_engine));
 insert into nimena_v2.operations_audit(actor_id,action,details) values(p_actor,'honorary_evidence_scan',jsonb_build_object('case_id',c.id,'version',c.version,'evidence_id',e.id,'verdict',p_verdict,'digest',p_digest,'engine',p_engine));
 return true;
end $$;
create function nimena_v2.honorary_verify_evidence(p_case uuid,p_version integer,p_evidence uuid,p_reference text,p_note text,p_conflict_free boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; e nimena_v2.evidence%rowtype;
begin
 if p_conflict_free is distinct from true or not nimena_v2.can_review_case(p_case,p_version,'secretariat') or not nimena_v2.honorary_staff(actor,'secretariat') or length(btrim(coalesce(p_reference,''))) not between 3 and 500 or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Independent assigned Secretariat verification and reference required';end if;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.grade<>'honorary' or c.stage<>'screening' or not c.test_only then raise exception 'Current Honorary screening required';end if;
 select * into e from nimena_v2.evidence where id=p_evidence and case_id=c.id and version=c.version for update;
 if not found or e.scan_state<>'clean' or e.verified_at is not null or e.sha256 is null or not exists(select 1 from nimena_v2.evidence_scan_audit a where a.evidence_id=e.id and a.digest=e.sha256 and a.verdict='clean') then raise exception 'Trusted clean scan required before independent verification';end if;
 update nimena_v2.evidence set verified_at=now(),verified_by=actor,verification_method='Controlled test reviewer recorded reference: '||btrim(p_reference) where id=e.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'secretariat','honorary_document_verified','screening','screening',btrim(p_note),jsonb_build_object('reference',btrim(p_reference),'evidence_id',e.id,'digest',e.sha256,'test_only',true));
 return true;
end $$;
create function public.v2_honorary_scan_target(p_case uuid,p_version integer,p_evidence uuid) returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.honorary_scan_target(p_case,p_version,p_evidence) $$;
create function public.v2_honorary_record_scan(p_case uuid,p_version integer,p_evidence uuid,p_actor uuid,p_path text,p_digest text,p_verdict text,p_engine text) returns boolean language sql security invoker set search_path='' as $$ select nimena_v2.honorary_record_scan(p_case,p_version,p_evidence,p_actor,p_path,p_digest,p_verdict,p_engine) $$;
create function public.v2_honorary_verify_evidence(p_case uuid,p_version integer,p_evidence uuid,p_reference text,p_note text,p_conflict_free boolean) returns boolean language sql security invoker set search_path='' as $$ select nimena_v2.honorary_verify_evidence(p_case,p_version,p_evidence,p_reference,p_note,p_conflict_free) $$;
revoke all on function nimena_v2.honorary_scan_target(uuid,integer,uuid),public.v2_honorary_scan_target(uuid,integer,uuid),nimena_v2.honorary_record_scan(uuid,integer,uuid,uuid,text,text,text,text),public.v2_honorary_record_scan(uuid,integer,uuid,uuid,text,text,text,text),nimena_v2.honorary_verify_evidence(uuid,integer,uuid,text,text,boolean),public.v2_honorary_verify_evidence(uuid,integer,uuid,text,text,boolean) from public,anon,authenticated;
grant execute on function nimena_v2.honorary_scan_target(uuid,integer,uuid),public.v2_honorary_scan_target(uuid,integer,uuid),nimena_v2.honorary_verify_evidence(uuid,integer,uuid,text,text,boolean),public.v2_honorary_verify_evidence(uuid,integer,uuid,text,text,boolean) to authenticated;
grant execute on function nimena_v2.honorary_record_scan(uuid,integer,uuid,uuid,text,text,text,text),public.v2_honorary_record_scan(uuid,integer,uuid,uuid,text,text,text,text) to service_role;
notify pgrst,'reload schema';
