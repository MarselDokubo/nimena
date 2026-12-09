-- NIMENA stakeholder guide 2026-12-07: isolated V2 foundation.
-- Apply only to a development database until acceptance tests pass.
create schema if not exists nimena_v2;
revoke all on schema nimena_v2 from public,anon,authenticated;
create table nimena_v2.appointments (
 user_id uuid not null references auth.users(id), office text not null check(office in ('secretariat','committee','committee_chair','board','board_chair','national_chair','council','council_chair','finance','auditor')),
 authority text not null check(length(trim(authority))>0), starts_at timestamptz not null, ends_at timestamptz, revoked_at timestamptz, primary key(user_id,office), check(ends_at is null or ends_at>starts_at)
);
create table nimena_v2.cases (
 id uuid primary key default gen_random_uuid(), reference text unique not null default ('NIM-V2-'||upper(replace(gen_random_uuid()::text,'-',''))),
 applicant_id uuid references auth.users(id), initiator_id uuid not null references auth.users(id),
 grade text not null check(grade in ('student','graduate','associate','corporate','fellow','honorary')),
 route text not null, intake text not null check(intake in ('application','fellow_led','council_led')),
 stage text not null default 'draft' check(stage in ('draft','submitted','screening','committee_review','committee_chair','board_review','board_chair','national_chair','council','final_list','conditions','active','awaiting_information','deferred','declined','withdrawn')),
 version integer not null default 1 check(version>0), test_only boolean not null default true check(test_only),
 created_at timestamptz not null default now(),
 check((grade='honorary' and intake in ('fellow_led','council_led')) or (grade<>'honorary' and intake='application' and applicant_id=initiator_id))
);
create table nimena_v2.versions (
 case_id uuid references nimena_v2.cases(id), version integer not null, snapshot jsonb not null check(jsonb_typeof(snapshot)='object'), submitted_at timestamptz, declaration text, primary key(case_id,version)
);
create table nimena_v2.events (
 id bigint generated always as identity primary key, case_id uuid not null references nimena_v2.cases(id), version integer not null, actor_id uuid not null references auth.users(id), office text not null, action text not null, from_stage text not null, to_stage text not null, note text not null, authority jsonb not null default '{}', created_at timestamptz not null default now()
);
create table nimena_v2.evidence (
 id uuid primary key default gen_random_uuid(), case_id uuid not null, version integer not null, category text not null, object_path text, evidence_url text, sha256 text, scan_state text not null default 'pending' check(scan_state in ('pending','clean','rejected')), verified_by uuid references auth.users(id), verified_at timestamptz, verification_method text, foreign key(case_id,version) references nimena_v2.versions(case_id,version)
);
create table nimena_v2.directory (
 person_id uuid primary key, user_id uuid unique not null references auth.users(id), display_name text not null, membership_number text unique not null, grade text not null, financial_valid_until timestamptz not null, fellowship_source text check(fellowship_source in ('NIMENA','NSE')), fellowship_verified_until timestamptz, verification_reference text not null, available boolean not null default false
);
create table nimena_v2.endorsements (
 id uuid primary key default gen_random_uuid(), case_id uuid not null, version integer not null, person_id uuid not null references nimena_v2.directory(person_id), state text not null default 'requested' check(state in ('requested','under_review','clarification_required','endorsed','declined','withdrawn','expired','invalidated','replaced')),
 attestation jsonb, endorsed_at timestamptz, foreign key(case_id,version) references nimena_v2.versions(case_id,version), unique(case_id,version,person_id)
);
create table nimena_v2.tariffs (
 id uuid primary key default gen_random_uuid(), grade text not null, fee_code text not null, amount_kobo bigint not null check(amount_kobo>=0), timing text not null check(timing in ('initial','post_approval')), currency text not null default 'NGN', effective_from date, authority text, enabled boolean not null default false, check(not enabled or (effective_from is not null and authority is not null))
);
insert into nimena_v2.tariffs(grade,fee_code,amount_kobo,timing) values ('fellow','A013',2500000,'initial'),('fellow','A016/A006',50000000,'post_approval'),('honorary','A015',250000000,'post_approval');
create table nimena_v2.invoices (
 id uuid primary key default gen_random_uuid(), case_id uuid not null references nimena_v2.cases(id), tariff_id uuid not null references nimena_v2.tariffs(id), payer_id uuid references auth.users(id), payer_authority text, amount_kobo bigint not null check(amount_kobo>=0), state text not null default 'pending' check(state in ('pending','confirmed','failed','refunded','disputed','waived')), provider_reference text unique, verified_at timestamptz, authority text, unique(case_id,tariff_id)
);
create table nimena_v2.final_lists (
 id uuid primary key default gen_random_uuid(), reference text not null unique, version integer not null default 1, content jsonb not null, approved_by uuid references auth.users(id), approved_at timestamptz, content_digest text
);
create table nimena_v2.certificates (
 id uuid primary key default gen_random_uuid(), case_id uuid not null references nimena_v2.cases(id), version integer not null, template_version text not null, state text not null default 'draft' check(state in ('draft','awaiting_endorsement','returned','endorsed','issued','superseded','revoked')), content_digest text, signer_id uuid references auth.users(id), signed_at timestamptz, signature_evidence jsonb, unique(case_id,version), check(state not in ('endorsed','issued') or (content_digest is not null and signer_id is not null and signed_at is not null and signature_evidence is not null))
);
create table nimena_v2.outbox (
 id uuid primary key default gen_random_uuid(), event_id bigint not null references nimena_v2.events(id), recipient_id uuid not null references auth.users(id), kind text not null, state text not null default 'pending' check(state in ('pending','sent','failed')), attempts integer not null default 0, provider_id text, unique(event_id,recipient_id,kind)
);
-- All V2 relations remain private, with no client grants. No production decisions enabled.
do $$ declare t record; begin for t in select tablename from pg_tables where schemaname='nimena_v2' loop execute format('alter table nimena_v2.%I enable row level security',t.tablename); end loop; end $$;
revoke all on all tables in schema nimena_v2 from public,anon,authenticated;
revoke all on all sequences in schema nimena_v2 from public,anon,authenticated;
