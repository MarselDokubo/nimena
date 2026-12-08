-- V2 private workflow guard. Not an exposed RPC. Test-only until acceptance.
create table nimena_v2.clearances (
 case_id uuid not null, version integer not null,
 kind text not null check(kind in ('intake','initial_finance','screening','nomination','review_body','council','final_list','final_finance','conditions','recognition')),
 verified_by uuid not null references auth.users(id), authority text not null check(length(btrim(authority))>0),
 details jsonb not null check(jsonb_typeof(details)='object' and details<>'{}'::jsonb),
 verified_at timestamptz not null default now(), valid_until timestamptz, revoked_at timestamptz,
 primary key(case_id,version,kind), foreign key(case_id,version) references nimena_v2.versions(case_id,version)
);
alter table nimena_v2.clearances enable row level security;
revoke all on nimena_v2.clearances from public,anon,authenticated;
create table nimena_v2.recusal (
 case_id uuid not null references nimena_v2.cases(id), actor_id uuid not null references auth.users(id),
 reason text not null, recorded_at timestamptz not null default now(), primary key(case_id,actor_id)
);
alter table nimena_v2.recusal enable row level security;
revoke all on nimena_v2.recusal from public,anon,authenticated;
create function nimena_v2.has_clearance(p_case uuid,p_version integer,p_kind text) returns boolean
language sql stable set search_path='' as $$
 select exists(select 1 from nimena_v2.clearances where case_id=p_case and version=p_version and kind=p_kind and revoked_at is null and (valid_until is null or valid_until>now()))
$$;
create function nimena_v2.sponsorship_clear(p_case uuid) returns boolean
language sql stable set search_path='' as $$
 select case
 when c.grade in ('student','graduate','associate') then true
 when c.grade='honorary' and c.intake='council_led' then nimena_v2.has_clearance(c.id,c.version,'nomination')
 else (select count(distinct d.person_id)>=2
 from nimena_v2.endorsements e join nimena_v2.directory d on d.person_id=e.person_id
 join auth.users u on u.id=d.user_id
 where e.case_id=c.id and e.version=c.version and e.state='endorsed' and e.endorsed_at is not null
 and e.attestation @> '{"supports":true,"reviewed_version":true,"conflict_free":true}'::jsonb
 and coalesce(length(btrim(e.attestation->>'relationship')),0)>0
 and coalesce(length(btrim(e.attestation->>'acquaintance')),0)>0
 and coalesce(length(btrim(e.attestation->>'professional_basis')),0)>0
 and coalesce(length(btrim(e.attestation->>'character_competence')),0)>0
 and e.attestation ? 'discrepancies'
 and d.financial_valid_until>now() and length(btrim(d.verification_reference))>0
 and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())
 and d.user_id is distinct from c.applicant_id
 and (case when c.grade='corporate' then d.grade='corporate' else d.fellowship_source in ('NIMENA','NSE') and d.fellowship_verified_until>now() end))
 end from nimena_v2.cases c where c.id=p_case
$$;
create function nimena_v2.advance(p_case uuid,p_version integer,p_office text,p_action text,p_note text,p_conflict_free boolean)
returns text language plpgsql set search_path='' as $$
declare c nimena_v2.cases%rowtype; a nimena_v2.appointments%rowtype; actor uuid:=auth.uid(); target text; ordinary boolean; event_key bigint;
begin
 if actor is null or (auth.jwt()->>'aal') is distinct from 'aal2' or p_conflict_free is distinct from true then raise exception 'MFA and conflict declaration required'; end if;
 if not exists(select 1 from auth.users where id=actor and email_confirmed_at is not null and not is_anonymous and (banned_until is null or banned_until<=now())) then raise exception 'Verified active account required'; end if;
 if length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Decision reasons required'; end if;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.applicant_id=actor or c.initiator_id=actor then raise exception 'Unavailable or conflicted case'; end if;
 if exists(select 1 from nimena_v2.recusal where case_id=c.id and actor_id=actor) then raise exception 'Recused actor'; end if;
 select * into a from nimena_v2.appointments where user_id=actor and office=p_office and starts_at<=now() and (ends_at is null or ends_at>now()) and revoked_at is null;
 if not found then raise exception 'Current office appointment required'; end if;
 ordinary:=c.grade in ('student','graduate','associate','corporate');
 case
 when c.stage='submitted' and p_office='secretariat' and p_action='start_screening' then target:='screening';
 when c.stage='screening' and p_office='secretariat' and p_action='route' then target:=case when ordinary then 'committee_review' else 'board_review' end;
 when c.stage='committee_review' and ordinary and p_office='committee' and p_action='recommend' then target:='committee_chair';
 when c.stage='board_review' and not ordinary and p_office='board' and p_action='recommend' then target:='board_chair';
 when c.stage='committee_chair' and ordinary and p_office='committee_chair' and p_action='approve' then target:='national_chair';
 when c.stage='board_chair' and not ordinary and p_office='board_chair' and p_action='approve' then target:='national_chair';
 when c.stage='national_chair' and p_office='national_chair' and p_action='approve' then target:='council';
 -- Collective Council decisions and locked final lists require separate transaction services.
 -- Deliberately no single-person approval, list approval or activation shortcut here.
 when c.stage='screening' and p_office='secretariat' and p_action='request_information' then target:='awaiting_information';
 when ((c.stage='committee_chair' and ordinary and p_office='committee_chair') or (c.stage='board_chair' and not ordinary and p_office='board_chair') or (c.stage='national_chair' and p_office='national_chair')) and p_action='return_review' then target:=case when ordinary then 'committee_review' else 'board_review' end;
 else raise exception 'Invalid transition';
 end case;
 if not exists(select 1 from nimena_v2.versions where case_id=c.id and version=c.version and submitted_at is not null) then raise exception 'Submitted version required'; end if;
 if p_action in ('route','recommend','approve') then
   if not nimena_v2.has_clearance(c.id,c.version,'intake') or not nimena_v2.has_clearance(c.id,c.version,'initial_finance') or not nimena_v2.has_clearance(c.id,c.version,'screening') then raise exception 'Intake, initial finance and screening clearance required'; end if;
   if not coalesce(nimena_v2.sponsorship_clear(c.id),false) then raise exception 'Sponsorship clearance required'; end if;
   if c.grade='honorary' and not nimena_v2.has_clearance(c.id,c.version,'nomination') then raise exception 'Nomination clearance required'; end if;
   if exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and (scan_state<>'clean' or verified_at is null or sha256 is null)) then raise exception 'Evidence verification incomplete'; end if;
   if p_action in ('recommend','approve') and not nimena_v2.has_clearance(c.id,c.version,'review_body') then raise exception 'Recorded collective recommendation required'; end if;
 end if;
 if p_action='return_review' then
   update nimena_v2.clearances set revoked_at=now() where case_id=c.id and version=c.version and kind in ('review_body','council','final_list','conditions','final_finance','recognition') and revoked_at is null;
 end if;
 update nimena_v2.cases set stage=target where id=c.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority)
 values(c.id,c.version,actor,p_office,p_action,c.stage,target,btrim(p_note),jsonb_build_object('appointment',a.authority,'starts_at',a.starts_at,'ends_at',a.ends_at,'conflict_free',true)) returning id into event_key;
 insert into nimena_v2.outbox(event_id,recipient_id,kind) values(event_key,c.initiator_id,'case_status_changed');
 return target;
end $$;
revoke all on all functions in schema nimena_v2 from public,anon,authenticated;
-- Do not expose until role-scoped case assignments, verified clearance writers,
-- collective decision services and isolated database tests are implemented.
