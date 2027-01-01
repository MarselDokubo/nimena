create extension if not exists pg_cron;
create extension if not exists pg_net;
create or replace function nimena_v2.schedule_mail_dispatch() returns void language plpgsql security definer set search_path='' as $$
declare token text;
begin
 if not exists(select 1 from nimena_v2.outbox o join nimena_v2.events e on e.id=o.event_id where o.state in ('pending','failed') and o.attempts<5 and o.next_attempt_at<=now() and (o.lease_until is null or o.lease_until<now()) and e.created_at>now()-interval '23 hours') then return; end if;
 select decrypted_secret into token from vault.decrypted_secrets where name='nimena_v2_mail_scheduler' limit 1;
 if token is null then return; end if;
 perform net.http_post(url:='https://nimena-membership-portal.vercel.app/api/internal/v2-mail',headers:=jsonb_build_object('Authorization','Bearer '||token,'Content-Type','application/json'),body:='{}'::jsonb,timeout_milliseconds:=30000);
end $$;
revoke all on function nimena_v2.schedule_mail_dispatch() from public,anon,authenticated,service_role;
select cron.schedule('nimena-v2-mail-retry','* * * * *','select nimena_v2.schedule_mail_dispatch()');
