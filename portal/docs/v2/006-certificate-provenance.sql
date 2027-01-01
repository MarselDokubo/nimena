-- Certificate provenance and release guard. Actual signer and PDF renderer are external dependencies.
create table nimena_v2.certificate_templates (
 id uuid primary key default gen_random_uuid(), grade text not null check(grade in ('student','graduate','associate','corporate','fellow','honorary')),
 version integer not null check(version>0), wording text not null, submitted_by uuid not null references auth.users(id),
 submitted_at timestamptz not null default now(), approved_by uuid references auth.users(id), approved_at timestamptz, approval_reference text,
 logo_digest text, accent_hex text, signature_green_hex text, font_manifest jsonb,
 unique(grade,version), check(approved_at is null or (approved_by is not null and approval_reference is not null and logo_digest ~ '^[0-9a-f]{64}$' and accent_hex ~ '^#[0-9A-Fa-f]{6}$' and signature_green_hex ~ '^#[0-9A-Fa-f]{6}$' and font_manifest is not null))
);
alter table nimena_v2.certificate_templates enable row level security;
revoke all on nimena_v2.certificate_templates from public,anon,authenticated;
alter table nimena_v2.certificates add column template_id uuid references nimena_v2.certificate_templates(id), add column register_snapshot jsonb, add column draft_object text, add column signed_object text;
create function nimena_v2.submit_certificate_wording(p_grade text,p_version integer,p_wording text) returns uuid
language plpgsql set search_path='' as $$
declare actor uuid:=nimena_v2.require_office('committee'); t uuid;
begin
 if length(btrim(coalesce(p_wording,''))) not between 20 and 12000 then raise exception 'Certificate wording required'; end if;
 insert into nimena_v2.certificate_templates(grade,version,wording,submitted_by) values(p_grade,p_version,btrim(p_wording),actor) returning id into t;
 return t;
end $$;
create function nimena_v2.prepare_certificate(p_case uuid,p_template uuid) returns uuid
language plpgsql set search_path='' as $$
declare actor uuid:=nimena_v2.require_office('secretariat'); c nimena_v2.cases%rowtype; t nimena_v2.certificate_templates%rowtype; m nimena_v2.register%rowtype; result_id uuid; next_version integer; member_name text;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'active' then raise exception 'Activated case required'; end if;
 perform nimena_v2.check_case_actor(c.id,actor);
 if not exists(select 1 from nimena_v2.assignments where case_id=c.id and user_id=actor and office='secretariat' and revoked_at is null) then raise exception 'Active assignment required'; end if;
 select * into m from nimena_v2.register where case_id=c.id and grade=c.grade;
 if not found then raise exception 'Register record required'; end if;
 select * into t from nimena_v2.certificate_templates where id=p_template and grade=c.grade and approved_at is not null;
 if not found or t.logo_digest is null or t.accent_hex is null or t.signature_green_hex is null or t.font_manifest is null then raise exception 'Approved template and assets required'; end if;
 select snapshot->>'full_name' into member_name from nimena_v2.versions where case_id=c.id and version=c.version and submitted_at is not null;
 if length(btrim(coalesce(member_name,'')))=0 then raise exception 'Approved name required'; end if;
 select coalesce(max(version),0)+1 into next_version from nimena_v2.certificates where case_id=c.id;
 insert into nimena_v2.certificates(case_id,version,template_version,template_id,register_snapshot)
 values(c.id,next_version,t.version::text,t.id,jsonb_build_object('name',member_name,'grade',m.grade,'number',m.membership_number,'effective_date',m.effective_date,'approval_date',m.approved_at,'test_only',true)) returning id into result_id;
 return result_id;
end $$;
-- Fail closed until a trusted signing adapter verifies actual signed PDF bytes,
-- certificate chain, authorized signer, approved appearance and digest.
create function nimena_v2.block_unverified_certificate_release() returns trigger language plpgsql set search_path='' as $$
begin
 if new.state in ('endorsed','issued') then raise exception 'Secure signing and verification adapter is not configured'; end if;
 return new;
end $$;
create trigger require_secure_signing before insert or update on nimena_v2.certificates for each row execute function nimena_v2.block_unverified_certificate_release();
revoke all on all functions in schema nimena_v2 from public,anon,authenticated;
