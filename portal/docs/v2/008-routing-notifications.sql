-- Apply after 007 in isolated V2 development database.
-- Route institutional tasks from committed events, never from email or client claims.
alter table nimena_v2.outbox add column read_at timestamptz, add column next_attempt_at timestamptz not null default now(), add column sent_at timestamptz, add column last_error text;
create index v2_outbox_delivery on nimena_v2.outbox(next_attempt_at) where state in ('pending','failed');
create function nimena_v2.route_event() returns trigger language plpgsql set search_path='' as $$
declare c nimena_v2.cases%rowtype; target text;
begin
 select * into strict c from nimena_v2.cases where id=new.case_id;
 if new.from_stage=new.to_stage then return new; end if;
 target:=case new.to_stage
 when 'submitted' then 'secretariat' when 'screening' then 'secretariat'
 when 'committee_review' then 'committee' when 'committee_chair' then 'committee_chair'
 when 'board_review' then 'board' when 'board_chair' then 'board_chair'
 when 'national_chair' then 'national_chair' when 'council' then 'council'
 when 'final_list' then 'council_chair' when 'conditions' then 'finance' else null end;
 if target is null then return new; end if;
 -- Intake queue is shared by currently appointed Secretariat staff.
 -- Professional and other governance queues require explicit case assignments.
 if target='secretariat' then
 insert into nimena_v2.assignments(case_id,office,user_id)
 select c.id,a.office,a.user_id from nimena_v2.appointments a join auth.users u on u.id=a.user_id
 where a.office=target and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now())
 and a.user_id is distinct from c.applicant_id and a.user_id<>c.initiator_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())
 and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=a.user_id)
 on conflict(case_id,office,user_id) do nothing;
 end if;
 insert into nimena_v2.outbox(event_id,recipient_id,kind)
 select new.id,a.user_id,'action_required' from nimena_v2.assignments s join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office join auth.users u on u.id=a.user_id
 where s.case_id=c.id and s.office=target and s.revoked_at is null and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now())
 and a.user_id is distinct from c.applicant_id and a.user_id<>c.initiator_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())
 and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=a.user_id)
 on conflict(event_id,recipient_id,kind) do nothing;
 return new;
end $$;
create trigger route_committed_event after insert on nimena_v2.events for each row execute function nimena_v2.route_event();
create function nimena_v2.notifications() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=nimena_v2.verified_actor(); result jsonb;
begin
 select coalesce(jsonb_agg(to_jsonb(x) order by x.event_id desc),'[]'::jsonb) into result from
 (select o.id,o.event_id,o.kind,o.read_at,c.id as case_id,c.reference,e.to_stage,e.created_at
 from nimena_v2.outbox o join nimena_v2.events e on e.id=o.event_id join nimena_v2.cases c on c.id=e.case_id
 where o.recipient_id=u and (c.initiator_id=u or ((auth.jwt()->>'aal')='aal2' and exists(select 1 from nimena_v2.assignments s join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office where s.case_id=c.id and s.user_id=u and s.revoked_at is null and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now())) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=u)))
 order by e.id desc limit 100) x;
 return result;
end $$;
create function nimena_v2.read_notification(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 update nimena_v2.outbox set read_at=coalesce(read_at,now()) where id=p_id and recipient_id=nimena_v2.verified_actor();
end $$;
create function public.v2_notifications() returns jsonb language sql set search_path='' as $$select nimena_v2.notifications()$$;
create function public.v2_read_notification(p_id uuid) returns void language sql set search_path='' as $$select nimena_v2.read_notification(p_id)$$;
revoke all on function nimena_v2.route_event(),nimena_v2.notifications(),nimena_v2.read_notification(uuid),public.v2_notifications(),public.v2_read_notification(uuid) from public,anon,authenticated;
grant execute on function nimena_v2.notifications(),nimena_v2.read_notification(uuid),public.v2_notifications(),public.v2_read_notification(uuid) to authenticated;
-- Delivery worker deliberately separate: no network calls or secrets inside approval transaction.
