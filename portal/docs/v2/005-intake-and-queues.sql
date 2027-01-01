-- Draft intake and assigned queues. Private services, no public grants.
create table nimena_v2.assignments (
 case_id uuid not null references nimena_v2.cases(id), office text not null, user_id uuid not null references auth.users(id), assigned_at timestamptz not null default now(), revoked_at timestamptz, primary key(case_id,office,user_id)
);
alter table nimena_v2.assignments enable row level security;
revoke all on nimena_v2.assignments from public,anon,authenticated;
create function nimena_v2.create_draft(p_grade text,p_route text,p_snapshot jsonb) returns uuid language plpgsql set search_path='' as $$
declare actor uuid:=auth.uid(); c uuid;
begin
 if actor is null or not exists(select 1 from auth.users where id=actor and email_confirmed_at is not null and not is_anonymous and (banned_until is null or banned_until<=now())) then raise exception 'Verified account required'; end if;
 if p_grade not in ('student','graduate','associate','corporate','fellow') or p_grade is null then raise exception 'Honorary Fellowship requires authorized nomination'; end if;
 if length(btrim(coalesce(p_route,''))) not between 1 and 80 or jsonb_typeof(p_snapshot) is distinct from 'object' or octet_length(p_snapshot::text)>100000 then raise exception 'Invalid draft'; end if;
 insert into nimena_v2.cases(applicant_id,initiator_id,grade,route,intake) values(actor,actor,p_grade,p_route,'application') returning id into c;
 insert into nimena_v2.versions(case_id,version,snapshot) values(c,1,p_snapshot);
 return c;
end $$;
create function nimena_v2.save_draft(p_case uuid,p_version integer,p_snapshot jsonb) returns void language plpgsql set search_path='' as $$
declare c nimena_v2.cases%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or auth.uid() is null or c.initiator_id<>auth.uid() or c.stage<>'draft' or c.version<>p_version then raise exception 'Editable draft required'; end if;
 if jsonb_typeof(p_snapshot) is distinct from 'object' or octet_length(p_snapshot::text)>100000 then raise exception 'Invalid draft'; end if;
 update nimena_v2.versions set snapshot=p_snapshot where case_id=c.id and version=c.version and submitted_at is null;
 if not found then raise exception 'Submitted version cannot be edited'; end if;
end $$;
create function nimena_v2.submit_draft(p_case uuid,p_version integer,p_declaration text) returns text language plpgsql set search_path='' as $$
declare c nimena_v2.cases%rowtype; v nimena_v2.versions%rowtype; e bigint;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or auth.uid() is null or c.initiator_id<>auth.uid() or c.stage<>'draft' or c.version<>p_version then raise exception 'Editable draft required'; end if;
 select * into v from nimena_v2.versions where case_id=c.id and version=c.version;
 if not found or v.submitted_at is not null or length(btrim(coalesce(v.snapshot->>'full_name','')))=0 or length(btrim(coalesce(p_declaration,''))) not between 3 and 500 then raise exception 'Complete declaration and applicant identity required'; end if;
 if not nimena_v2.has_clearance(c.id,c.version,'intake') or not nimena_v2.has_clearance(c.id,c.version,'initial_finance') then raise exception 'Intake and initial fee clearance required'; end if;
 if c.grade='honorary' and not nimena_v2.has_clearance(c.id,c.version,'nomination') then raise exception 'Nomination authority required'; end if;
 update nimena_v2.versions set submitted_at=now(),declaration=p_declaration where case_id=c.id and version=c.version;
 update nimena_v2.cases set stage='submitted' where id=c.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note) values(c.id,c.version,auth.uid(),'initiator','submit','draft','submitted','Submitted declaration recorded') returning id into e;
 insert into nimena_v2.outbox(event_id,recipient_id,kind) values(e,c.initiator_id,'application_submitted');
 return c.reference;
end $$;
create function nimena_v2.queue(p_office text) returns table(case_id uuid,reference text,grade text,stage text,version integer) language plpgsql stable set search_path='' as $$
declare actor uuid:=nimena_v2.require_office(p_office);
begin
 return query select c.id,c.reference,c.grade,c.stage,c.version from nimena_v2.cases c join nimena_v2.assignments a on a.case_id=c.id and a.user_id=actor and a.office=p_office and a.revoked_at is null
 where (p_office not in ('committee','committee_chair','board','board_chair') or (p_office in ('committee','committee_chair') and c.grade in ('student','graduate','associate','corporate')) or (p_office in ('board','board_chair') and c.grade in ('fellow','honorary')));
end $$;
-- Additional assignment gate at mutation boundary (no unassigned reviewer decisions).
create function nimena_v2.require_review_assignment() returns trigger language plpgsql set search_path='' as $$
begin
 if new.office in ('committee','committee_chair','board','board_chair','national_chair','council','council_chair','secretariat','finance') and not exists(select 1 from nimena_v2.assignments where case_id=new.case_id and office=new.office and user_id=new.actor_id and revoked_at is null) then raise exception 'Active case assignment required'; end if;
 return new;
end $$;
create trigger require_review_assignment before insert on nimena_v2.events for each row execute function nimena_v2.require_review_assignment();
create function nimena_v2.guard_submitted_version() returns trigger language plpgsql set search_path='' as $$
begin
 if old.submitted_at is not null then raise exception 'Submitted application versions are immutable'; end if;
 if tg_op='DELETE' then return old; end if; return new;
end $$;
create trigger immutable_submitted_version before update or delete on nimena_v2.versions for each row execute function nimena_v2.guard_submitted_version();
revoke all on all functions in schema nimena_v2 from public,anon,authenticated;
-- Nomination creation withheld until verified nomination authority and nonmembership service exists.
