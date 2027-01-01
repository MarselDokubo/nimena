
-- Sandbox renewal reminders use a dedicated queue, never fabricate human approval/audit events.
create table nimena_v2.subscription_test_reminders(
 id uuid primary key default gen_random_uuid(),
 invoice_id uuid not null references nimena_v2.subscription_test_invoices(id),
 offset_days integer not null check(offset_days in (0,7,30)),
 state text not null default 'pending' check(state in ('pending','failed','sent','cancelled')),
 attempts integer not null default 0,
 lease_token uuid,lease_until timestamptz,next_attempt_at timestamptz not null default now(),
 provider_id text,sent_at timestamptz,last_error text,created_at timestamptz not null default now(),
 unique(invoice_id,offset_days)
);
alter table nimena_v2.subscription_test_reminders enable row level security;
revoke all on nimena_v2.subscription_test_reminders from public,anon,authenticated;
create function nimena_v2.queue_subscription_test_reminders() returns integer language plpgsql security definer set search_path='' as $$
declare d date:=(now() at time zone 'Africa/Lagos')::date;n integer;
begin
 if exists(select 1 from nimena_v2.subscription_policies where enabled) then return 0;end if;
 insert into nimena_v2.subscription_test_reminders(invoice_id,offset_days)
 select i.id,o.days from nimena_v2.subscription_test_invoices i join nimena_v2.register r on r.user_id=i.user_id and r.case_id=i.case_id and r.grade=i.grade and r.membership_number=i.membership_number
 join nimena_v2.cases c on c.id=r.case_id and c.stage='active' and c.test_only and c.discarded_at is null
 join nimena_v2.test_access a on a.user_id=r.user_id and a.enabled join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not u.is_anonymous and lower(u.email)=lower(i.payer_email) and (u.banned_until is null or u.banned_until<=now())
 cross join (values(0),(7),(30))o(days)
 where i.state in ('unpaid','initializing','ready','initialization_unknown','failed','abandoned') and r.membership_number like 'TEST-V2-%' and d between i.period_start and i.period_end and d=i.due_date+o.days
 on conflict(invoice_id,offset_days) do nothing;
 get diagnostics n=row_count;return n;
end $$;
create function nimena_v2.claim_subscription_test_reminders() returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 if exists(select 1 from nimena_v2.subscription_policies where enabled) then return '[]'::jsonb;end if;
 with eligible as (
 select q.id,i.reference,i.membership_number,i.period_start,i.period_end,i.amount_kobo,i.due_date,u.email
 from nimena_v2.subscription_test_reminders q join nimena_v2.subscription_test_invoices i on i.id=q.invoice_id
 join nimena_v2.register r on r.user_id=i.user_id and r.case_id=i.case_id and r.grade=i.grade and r.membership_number=i.membership_number
 join nimena_v2.cases c on c.id=r.case_id and c.test_only and c.stage='active' and c.discarded_at is null
 join nimena_v2.test_access a on a.user_id=r.user_id and a.enabled join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not u.is_anonymous and lower(u.email)=lower(i.payer_email) and (u.banned_until is null or u.banned_until<=now())
 where q.state in ('pending','failed') and q.attempts<5 and q.next_attempt_at<=now() and (q.lease_until is null or q.lease_until<now()) and q.created_at>now()-interval '23 hours' and i.state in ('unpaid','initializing','ready','initialization_unknown','failed','abandoned') and r.membership_number like 'TEST-V2-%' and (now() at time zone 'Africa/Lagos')::date between i.period_start and i.period_end
 order by q.next_attempt_at,q.id limit 3 for update of q skip locked
 ), claimed as (
 update nimena_v2.subscription_test_reminders q set attempts=q.attempts+1,lease_token=gen_random_uuid(),lease_until=now()+interval '2 minutes' from eligible x where q.id=x.id
 returning q.id,q.lease_token,x.reference,x.membership_number,x.period_start,x.period_end,x.amount_kobo,x.due_date,x.email
 )
 select coalesce(jsonb_agg(to_jsonb(claimed)),'[]'::jsonb) into result from claimed;
 return result;
end $$;
create function nimena_v2.finish_subscription_test_reminder(p_id uuid,p_lease uuid,p_provider text,p_error text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 update nimena_v2.subscription_test_reminders set state=case when p_provider is not null then 'sent' else 'failed' end,provider_id=p_provider,sent_at=case when p_provider is not null then now() else null end,last_error=case when p_provider is null then left(coalesce(p_error,'provider_failure'),100) else null end,next_attempt_at=now()+make_interval(mins=>power(2,attempts)::integer),lease_token=null,lease_until=null where id=p_id and lease_token=p_lease and state in ('pending','failed');
 return found;
end $$;
create function nimena_v2.cancel_settled_subscription_test_reminders() returns trigger language plpgsql set search_path='' as $$
begin
 if new.state in ('verified','reversed') and new.state is distinct from old.state then
 update nimena_v2.subscription_test_reminders set state='cancelled',lease_token=null,lease_until=null where invoice_id=new.id and state in ('pending','failed');
 end if;return new;
end $$;
create trigger cancel_settled_subscription_test_reminders after update of state on nimena_v2.subscription_test_invoices for each row execute function nimena_v2.cancel_settled_subscription_test_reminders();
create function public.v2_claim_subscription_test_reminders() returns jsonb language sql security invoker set search_path='' as $$select nimena_v2.claim_subscription_test_reminders()$$;
create function public.v2_finish_subscription_test_reminder(p_id uuid,p_lease uuid,p_provider text,p_error text) returns boolean language sql security invoker set search_path='' as $$select nimena_v2.finish_subscription_test_reminder(p_id,p_lease,p_provider,p_error)$$;
revoke all on function nimena_v2.queue_subscription_test_reminders(),nimena_v2.claim_subscription_test_reminders(),nimena_v2.finish_subscription_test_reminder(uuid,uuid,text,text),nimena_v2.cancel_settled_subscription_test_reminders(),public.v2_claim_subscription_test_reminders(),public.v2_finish_subscription_test_reminder(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function nimena_v2.claim_subscription_test_reminders(),nimena_v2.finish_subscription_test_reminder(uuid,uuid,text,text),public.v2_claim_subscription_test_reminders(),public.v2_finish_subscription_test_reminder(uuid,uuid,text,text) to service_role;
-- 00:10 WAT; 5 minutes after invoice generation.
select cron.schedule('nimena-v2-subscription-sandbox-reminders','10 23 * * *',$job$select nimena_v2.queue_subscription_test_reminders();$job$);
notify pgrst,'reload schema';
