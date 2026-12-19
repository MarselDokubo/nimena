
-- Separate V3 evaluation mail outbox, no V2 changes.
create table nimena_v3_config.renewal_test_mail (
 id uuid primary key default gen_random_uuid(),
 invoice_id uuid not null references nimena_v3_config.renewal_test_invoices(id),
 kind text not null check(kind in ('invoice','reminder_7','reminder_30','reminder_60','payment_verified')),
 state text not null default 'queued' check(state in ('queued','sending','provider_accepted','failed','delivery_unknown','cancelled')),
 attempts integer not null default 0 check(attempts between 0 and 5),
 next_attempt_at timestamptz not null default now(),
 first_attempt_at timestamptz,
 lease uuid,
 lease_until timestamptz,
 provider_id text,
 last_error text,
 created_at timestamptz not null default now(),
 unique(invoice_id,kind)
);
alter table nimena_v3_config.renewal_test_mail enable row level security;
revoke all on nimena_v3_config.renewal_test_mail from public,anon,authenticated;

create function nimena_v3_config.queue_renewal_test_mail() returns integer
language plpgsql security definer set search_path='' as $$
declare n integer;
begin
 -- A newly generated next-year specimen can be viewed but is not emailed before its period starts.
 insert into nimena_v3_config.renewal_test_mail(invoice_id,kind)
 select r.invoice_id,case r.milestone when 0 then 'invoice' else 'reminder_'||r.milestone end
 from nimena_v3_config.renewal_test_reminders r
 join nimena_v3_config.renewal_test_invoices i on i.id=r.invoice_id
 where i.period_start<=(now() at time zone 'Africa/Lagos')::date
 and not exists(select 1 from nimena_v3_config.renewal_test_attempts a where a.invoice_id=i.id and a.state in ('verified','reversed'))
 and r.milestone=(select max(r2.milestone) from nimena_v3_config.renewal_test_reminders r2 where r2.invoice_id=r.invoice_id)
 on conflict do nothing;
 get diagnostics n=row_count;
 -- Cancel unsent reminders for settled/reversed invoices and stale milestones.
 update nimena_v3_config.renewal_test_mail m set state='cancelled'
 where m.state in ('queued','failed') and m.kind<>'payment_verified' and
 (exists(select 1 from nimena_v3_config.renewal_test_attempts a where a.invoice_id=m.invoice_id and a.state in ('verified','reversed'))
 or exists(select 1 from nimena_v3_config.renewal_test_mail x where x.invoice_id=m.invoice_id and x.kind<>'payment_verified' and x.created_at>m.created_at));
 return n;
end $$;
create function nimena_v3_config.capture_renewal_test_payment_mail() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.state='verified' and old.state is distinct from 'verified' then
  update nimena_v3_config.renewal_test_mail set state='cancelled' where invoice_id=new.invoice_id and kind<>'payment_verified' and state in ('queued','failed');
  insert into nimena_v3_config.renewal_test_mail(invoice_id,kind) values(new.invoice_id,'payment_verified') on conflict do nothing;
 elsif new.state='reversed' then
  update nimena_v3_config.renewal_test_mail set state='cancelled' where invoice_id=new.invoice_id and state in ('queued','failed');
 end if;
 return new;
end $$;
create trigger v3_renewal_payment_mail after update of state on nimena_v3_config.renewal_test_attempts for each row execute function nimena_v3_config.capture_renewal_test_payment_mail();

create function public.v3_claim_renewal_test_mail() returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 perform nimena_v3_config.queue_renewal_test_mail();
 -- Provider idempotency is time-limited. Never blindly resend ambiguous older deliveries.
 update nimena_v3_config.renewal_test_mail set state='delivery_unknown',lease=null,lease_until=null
 where (state='sending' and lease_until<now() and (attempts>=5 or first_attempt_at<now()-interval '23 hours'))
 or (state in ('queued','failed') and first_attempt_at<now()-interval '23 hours');
 with candidates as (
 select m.id from nimena_v3_config.renewal_test_mail m
 join nimena_v3_config.renewal_test_invoices i on i.id=m.invoice_id
 join auth.users u on u.id=i.user_id
 join nimena_v3_config.actors a on a.user_id=u.id and a.enabled
 where ((m.state in ('queued','failed') and m.next_attempt_at<=now()) or (m.state='sending' and m.lease_until<now()))
 and m.attempts<5 and (m.first_attempt_at is null or m.first_attempt_at>now()-interval '23 hours')
 and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now())
 and exists(select 1 from nimena_v3_config.test_register t where t.user_id=i.user_id)
 and ((m.kind='payment_verified' and exists(select 1 from nimena_v3_config.renewal_test_attempts t where t.invoice_id=i.id and t.state='verified'))
 or (m.kind<>'payment_verified' and not exists(select 1 from nimena_v3_config.renewal_test_attempts t where t.invoice_id=i.id and t.state in ('verified','reversed'))))
 order by m.created_at limit 10 for update of m skip locked
 ), leased as (
 update nimena_v3_config.renewal_test_mail m set state='sending',attempts=m.attempts+1,first_attempt_at=coalesce(m.first_attempt_at,now()),lease=gen_random_uuid(),lease_until=now()+interval '2 minutes'
 from candidates c where c.id=m.id returning m.*
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',l.id,'lease',l.lease,'kind',l.kind,'email',lower(u.email),'membership_number',i.membership_number,'period_start',i.period_start,'period_end',i.period_end,'amount_minor',i.amount_minor,'currency',i.currency,'invoice_id',i.id)), '[]'::jsonb)
 into result from leased l join nimena_v3_config.renewal_test_invoices i on i.id=l.invoice_id join auth.users u on u.id=i.user_id;
 return result;
end $$;
create function public.v3_finish_renewal_test_mail(p_id uuid,p_lease uuid,p_provider text,p_error text) returns boolean
language plpgsql security definer set search_path='' as $$
begin
 update nimena_v3_config.renewal_test_mail set
 state=case when nullif(p_provider,'') is not null then 'provider_accepted' when attempts>=5 then 'delivery_unknown' else 'failed' end,
 provider_id=nullif(p_provider,''),last_error=left(p_error,100),lease=null,lease_until=null,
 next_attempt_at=now()+make_interval(mins=>least(60,5*attempts))
 where id=p_id and lease=p_lease and state='sending';
 return found;
end $$;
create function nimena_v3_config.dispatch_renewal_test_mail() returns void
language plpgsql security definer set search_path='' as $$
declare token text;
begin
 perform nimena_v3_config.queue_renewal_test_mail();
 if not exists(select 1 from nimena_v3_config.renewal_test_mail m join nimena_v3_config.renewal_test_invoices i on i.id=m.invoice_id
 where m.attempts<5 and ((m.state in ('queued','failed') and m.next_attempt_at<=now()) or (m.state='sending' and m.lease_until<now()))
 and exists(select 1 from nimena_v3_config.test_register t where t.user_id=i.user_id)
 and (m.first_attempt_at is null or m.first_attempt_at>now()-interval '23 hours')
 and ((m.kind='payment_verified' and exists(select 1 from nimena_v3_config.renewal_test_attempts a where a.invoice_id=i.id and a.state='verified'))
 or (m.kind<>'payment_verified' and not exists(select 1 from nimena_v3_config.renewal_test_attempts a where a.invoice_id=i.id and a.state in ('verified','reversed'))))) then return; end if;
 select decrypted_secret into token from vault.decrypted_secrets where name='nimena_v2_mail_scheduler' limit 1;
 if token is null then return; end if;
 perform net.http_post(url:='https://nimena-membership-portal.vercel.app/api/internal/v3-renewal-mail',headers:=jsonb_build_object('Authorization','Bearer '||token,'Content-Type','application/json'),body:='{}'::jsonb,timeout_milliseconds:=30000);
end $$;
revoke all on function nimena_v3_config.queue_renewal_test_mail(),nimena_v3_config.capture_renewal_test_payment_mail(),nimena_v3_config.dispatch_renewal_test_mail() from public,anon,authenticated;
revoke all on function public.v3_claim_renewal_test_mail(),public.v3_finish_renewal_test_mail(uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.v3_claim_renewal_test_mail(),public.v3_finish_renewal_test_mail(uuid,uuid,text,text) to service_role;
select cron.schedule('nimena-v3-subscription-sandbox-mail','*/5 * * * *','select nimena_v3_config.dispatch_renewal_test_mail()');
