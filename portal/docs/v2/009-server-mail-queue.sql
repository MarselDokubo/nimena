-- Server-only delivery queue. No recipient addresses exposed to applicant or staff clients.
alter table nimena_v2.outbox add column lease_token uuid, add column lease_until timestamptz;
create function nimena_v2.claim_mail() returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 with eligible as (
 select o.id,u.email,c.reference,c.id as case_id,o.kind,e.to_stage
 from nimena_v2.outbox o join nimena_v2.events e on e.id=o.event_id join nimena_v2.cases c on c.id=e.case_id join auth.users u on u.id=o.recipient_id join nimena_v2.test_access t on t.user_id=u.id and t.enabled
 where o.state in ('pending','failed') and o.attempts<5 and o.next_attempt_at<=now() and (o.lease_until is null or o.lease_until<now()) and e.created_at>now()-interval '23 hours' and c.test_only and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and u.email is not null
 and ((o.kind<>'action_required' and c.initiator_id=u.id) or (o.kind='action_required' and c.stage=e.to_stage and c.version=e.version and u.id<>c.initiator_id and u.id is distinct from c.applicant_id and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=u.id) and exists(select 1 from nimena_v2.assignments a join nimena_v2.appointments ap on ap.user_id=a.user_id and ap.office=a.office where a.case_id=c.id and a.user_id=u.id and a.revoked_at is null and ap.revoked_at is null and ap.starts_at<=now() and (ap.ends_at is null or ap.ends_at>now()) and a.office=case c.stage when 'submitted' then 'secretariat' when 'screening' then 'secretariat' when 'committee_review' then 'committee' when 'committee_chair' then 'committee_chair' when 'board_review' then 'board' when 'board_chair' then 'board_chair' when 'national_chair' then 'national_chair' when 'council' then 'council' when 'final_list' then 'council_chair' when 'conditions' then 'finance' end)))
 order by o.next_attempt_at,o.id limit 5 for update of o skip locked
 ), claimed as (update nimena_v2.outbox o set attempts=o.attempts+1,lease_token=gen_random_uuid(),lease_until=now()+interval '2 minutes' from eligible x where o.id=x.id returning o.id,o.lease_token,x.email,x.reference,x.case_id,x.kind,x.to_stage)
 select coalesce(jsonb_agg(to_jsonb(claimed)),'[]'::jsonb) into result from claimed;
 return result;
end $$;
create function nimena_v2.finish_mail(p_id uuid,p_lease uuid,p_provider text,p_error text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 update nimena_v2.outbox set state=case when p_provider is not null then 'sent' else 'failed' end,provider_id=p_provider,sent_at=case when p_provider is not null then now() else null end,last_error=case when p_provider is null then left(coalesce(p_error,'provider_failure'),100) else null end,next_attempt_at=now()+make_interval(mins=>power(2,attempts)::integer),lease_token=null,lease_until=null where id=p_id and lease_token=p_lease and state in ('pending','failed');
 return found;
end $$;
create function public.v2_claim_mail() returns jsonb language sql set search_path='' as $$select nimena_v2.claim_mail()$$;
create function public.v2_finish_mail(p_id uuid,p_lease uuid,p_provider text,p_error text) returns boolean language sql set search_path='' as $$select nimena_v2.finish_mail(p_id,p_lease,p_provider,p_error)$$;
revoke all on function nimena_v2.claim_mail(),nimena_v2.finish_mail(uuid,uuid,text,text),public.v2_claim_mail(),public.v2_finish_mail(uuid,uuid,text,text) from public,anon,authenticated;
grant usage on schema nimena_v2 to service_role;
grant execute on function nimena_v2.claim_mail(),nimena_v2.finish_mail(uuid,uuid,text,text),public.v2_claim_mail(),public.v2_finish_mail(uuid,uuid,text,text) to service_role;
