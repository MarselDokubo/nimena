-- Council governance and final-list transactions. Development only.
create table nimena_v2.council_decisions (
 id uuid primary key default gen_random_uuid(), case_id uuid not null, version integer not null,
 meeting_reference text not null, resolution_reference text not null, meeting_date date not null,
 governance_authority text not null, governance_evidence jsonb not null,
 outcome text not null check(outcome in ('approved','approved_with_conditions','deferred','clarification','declined')),
 conditions text, recorded_by uuid not null references auth.users(id), recorded_at timestamptz not null default now(),
 foreign key(case_id,version) references nimena_v2.versions(case_id,version),
 check(length(btrim(meeting_reference))>0 and length(btrim(resolution_reference))>0 and length(btrim(governance_authority))>0),
 check(jsonb_typeof(governance_evidence)='object'),
 check(outcome<>'approved_with_conditions' or coalesce(length(btrim(conditions)),0)>0)
);
create table nimena_v2.final_list_items (
 list_id uuid not null references nimena_v2.final_lists(id), case_id uuid not null, case_version integer not null,
 decision_id uuid not null references nimena_v2.council_decisions(id),
 approved_grade text not null, approved_route text not null, applicant_name text not null,
 primary key(list_id,case_id), foreign key(case_id,case_version) references nimena_v2.versions(case_id,version)
);
alter table nimena_v2.council_decisions enable row level security;
alter table nimena_v2.final_list_items enable row level security;
revoke all on nimena_v2.council_decisions,nimena_v2.final_list_items from public,anon,authenticated;
create function nimena_v2.require_office(p_office text) returns uuid language plpgsql stable set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if actor is null or (auth.jwt()->>'aal') is distinct from 'aal2' or not exists(select 1 from auth.users where id=actor and email_confirmed_at is not null and not is_anonymous and (banned_until is null or banned_until<=now())) then raise exception 'Verified MFA required'; end if;
 if not exists(select 1 from nimena_v2.appointments where user_id=actor and office=p_office and starts_at<=now() and (ends_at is null or ends_at>now()) and revoked_at is null) then raise exception 'Current office appointment required'; end if;
 return actor;
end $$;
create function nimena_v2.check_case_actor(p_case uuid,p_actor uuid) returns void language plpgsql stable set search_path='' as $$
begin
 if not exists(select 1 from nimena_v2.cases where id=p_case and applicant_id is distinct from p_actor and initiator_id<>p_actor) or exists(select 1 from nimena_v2.recusal where case_id=p_case and actor_id=p_actor) then raise exception 'Conflicted or unavailable case'; end if;
end $$;
create function nimena_v2.check_review_gates(p_case uuid,p_version integer) returns void language plpgsql stable set search_path='' as $$
declare c nimena_v2.cases%rowtype; k text;
begin
 select * into c from nimena_v2.cases where id=p_case;
 if not found or c.version<>p_version then raise exception 'Current case version required'; end if;
 foreach k in array array['intake','initial_finance','screening','review_body'] loop
   if not nimena_v2.has_clearance(c.id,c.version,k) then raise exception 'Missing current clearance: %',k; end if;
 end loop;
 if not coalesce(nimena_v2.sponsorship_clear(c.id),false) then raise exception 'Sponsorship hold'; end if;
 if c.grade='honorary' and not nimena_v2.has_clearance(c.id,c.version,'nomination') then raise exception 'Nomination hold'; end if;
 if exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and (scan_state<>'clean' or verified_at is null or sha256 is null)) then raise exception 'Evidence verification incomplete'; end if;
 if not exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and office='national_chair' and action='approve' and to_stage='council') then raise exception 'National Chairman approval missing'; end if;
end $$;
-- This service consumes a separately verified governance clearance. It is not a voting
-- engine and must not be exposed until meeting/quorum and reviewer assignment services exist.
create function nimena_v2.record_council_decision(p_case uuid,p_version integer,p_meeting text,p_resolution text,p_date date,p_outcome text,p_conditions text,p_note text,p_conflict_free boolean)
returns uuid language plpgsql set search_path='' as $$
declare actor uuid:=nimena_v2.require_office('council'); c nimena_v2.cases%rowtype; g nimena_v2.clearances%rowtype; d uuid; target text; e bigint;
begin
 if p_conflict_free is distinct from true or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Decision and conflict declaration required'; end if;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'council' or c.version<>p_version then raise exception 'Case is not in current Council queue'; end if;
 perform nimena_v2.check_case_actor(c.id,actor);
 perform nimena_v2.check_review_gates(c.id,c.version);
 select * into g from nimena_v2.clearances where case_id=c.id and version=c.version and kind='council' and revoked_at is null and (valid_until is null or valid_until>now()) for update;
 if not found or g.details->>'meeting_reference' is distinct from p_meeting or g.details->>'resolution_reference' is distinct from p_resolution or g.details->>'meeting_date' is distinct from p_date::text or g.details->>'outcome' is distinct from p_outcome or g.details->>'conditions' is distinct from p_conditions or not (g.details @> '{"quorum_verified":true,"participation_verified":true,"conflicts_checked":true}'::jsonb) then raise exception 'Verified collective Council decision required'; end if;
 if p_date is null or p_date>current_date then raise exception 'Invalid meeting date'; end if;
 target:=case p_outcome when 'approved' then 'final_list' when 'approved_with_conditions' then 'final_list' when 'deferred' then 'deferred' when 'clarification' then 'awaiting_information' when 'declined' then 'declined' end;
 if target is null then raise exception 'Unknown Council decision'; end if;
 insert into nimena_v2.council_decisions(case_id,version,meeting_reference,resolution_reference,meeting_date,governance_authority,governance_evidence,outcome,conditions,recorded_by)
 values(c.id,c.version,p_meeting,p_resolution,p_date,g.authority,g.details,p_outcome,p_conditions,actor) returning id into d;
 update nimena_v2.cases set stage=target where id=c.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'council',p_outcome,c.stage,target,btrim(p_note),jsonb_build_object('decision_id',d,'governance_authority',g.authority)) returning id into e;
 insert into nimena_v2.outbox(event_id,recipient_id,kind) values(e,c.initiator_id,'case_status_changed');
 return d;
end $$;
create function nimena_v2.approve_final_list(p_list uuid,p_version integer,p_note text,p_conflict_free boolean)
returns integer language plpgsql set search_path='' as $$
declare actor uuid:=nimena_v2.require_office('council_chair'); l nimena_v2.final_lists%rowtype; i record; c nimena_v2.cases%rowtype; d nimena_v2.council_decisions%rowtype; e bigint; n integer:=0; contents jsonb;
begin
 if p_conflict_free is distinct from true or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Decision and conflict declaration required'; end if;
 select * into l from nimena_v2.final_lists where id=p_list for update;
 if not found or l.version<>p_version or l.approved_at is not null then raise exception 'Unapproved current list required'; end if;
 -- Rebuild exact content from linked records, never from client-supplied grade/name overrides.
 select jsonb_agg(jsonb_build_object('case_id',x.case_id,'case_version',x.case_version,'decision_id',x.decision_id,'grade',x.approved_grade,'route',x.approved_route,'name',x.applicant_name) order by x.case_id) into contents from nimena_v2.final_list_items x where x.list_id=l.id;
 if contents is null or l.content is distinct from contents then raise exception 'List content mismatch or empty list'; end if;
 for i in select * from nimena_v2.final_list_items where list_id=l.id order by case_id for update loop
   select * into c from nimena_v2.cases where id=i.case_id for update;
   if not found or c.stage<>'final_list' or c.version<>i.case_version or c.grade<>i.approved_grade or c.route<>i.approved_route then raise exception 'List contains stale or unapproved case'; end if;
   select * into d from nimena_v2.council_decisions where id=i.decision_id and case_id=c.id and version=c.version and outcome in ('approved','approved_with_conditions');
   if not found then raise exception 'Council approval required'; end if;
   if not exists(select 1 from nimena_v2.versions v where v.case_id=c.id and v.version=c.version and v.snapshot->>'full_name'=i.applicant_name) then raise exception 'List name does not match submitted version'; end if;
   perform nimena_v2.check_case_actor(c.id,actor);
   perform nimena_v2.check_review_gates(c.id,c.version);
   if not nimena_v2.has_clearance(c.id,c.version,'council') then raise exception 'Council clearance lapsed'; end if;
   update nimena_v2.cases set stage='conditions' where id=c.id;
   insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority)
   values(c.id,c.version,actor,'council_chair','approve_final_list','final_list','conditions',btrim(p_note),jsonb_build_object('list_id',l.id,'list_version',l.version,'decision_id',d.id)) returning id into e;
   insert into nimena_v2.outbox(event_id,recipient_id,kind) values(e,c.initiator_id,'final_outcome');
   n:=n+1;
 end loop;
 update nimena_v2.final_lists set approved_by=actor,approved_at=now(),content_digest=encode(sha256(convert_to(contents::text,'UTF8')),'hex') where id=l.id;
 return n;
end $$;
create function nimena_v2.guard_locked_list() returns trigger language plpgsql set search_path='' as $$
begin
 if old.approved_at is not null then raise exception 'Approved final list is immutable'; end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end $$;
create trigger locked_final_list before update or delete on nimena_v2.final_lists for each row execute function nimena_v2.guard_locked_list();
create function nimena_v2.guard_locked_list_item() returns trigger language plpgsql set search_path='' as $$
declare locked boolean;
begin
 if tg_op<>'INSERT' then select approved_at is not null into locked from nimena_v2.final_lists where id=old.list_id for update; if locked then raise exception 'Approved list item is immutable'; end if; end if;
 if tg_op<>'DELETE' then select approved_at is not null into locked from nimena_v2.final_lists where id=new.list_id for update; if locked then raise exception 'Cannot modify approved list'; end if; return new; end if;
 return old;
end $$;
create trigger locked_final_list_item before insert or update or delete on nimena_v2.final_list_items for each row execute function nimena_v2.guard_locked_list_item();
revoke all on all functions in schema nimena_v2 from public,anon,authenticated;
