
-- V3-only annual renewals; evaluation data never conveys official standing.
create table nimena_v3_config.renewal_test_invoices (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id),
 membership_number text not null,
 member_name text not null,
 grade text not null,
 period_start date not null check (extract(month from period_start)=7 and extract(day from period_start)=1),
 period_end date not null check (period_end=(period_start+interval '1 year - 1 day')::date),
 charge_code text not null,
 rule_version text not null,
 amount_minor bigint not null check(amount_minor>0),
 currency text not null check(currency='NGN'),
 created_at timestamptz not null default now(),
 unique(user_id,period_start)
);
create table nimena_v3_config.renewal_test_attempts (
 reference text primary key check(reference ~ '^NIMV3REN-[a-f0-9]{32}$'),
 invoice_id uuid not null references nimena_v3_config.renewal_test_invoices(id),
 payer_email text not null,
 state text not null check(state in ('initializing','init_unknown','ready','verified','failed','abandoned','reversed')),
 checkout_url text,
 provider_id text unique,
 paid_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create unique index v3_renewal_one_unresolved on nimena_v3_config.renewal_test_attempts(invoice_id) where state in ('initializing','init_unknown','ready','verified','reversed');
create table nimena_v3_config.renewal_test_reminders (
 invoice_id uuid not null references nimena_v3_config.renewal_test_invoices(id),
 milestone integer not null check(milestone in (0,7,30,60)),
 created_at timestamptz not null default now(),
 primary key(invoice_id,milestone)
);
alter table nimena_v3_config.renewal_test_invoices enable row level security;
alter table nimena_v3_config.renewal_test_attempts enable row level security;
alter table nimena_v3_config.renewal_test_reminders enable row level security;
revoke all on nimena_v3_config.renewal_test_invoices,nimena_v3_config.renewal_test_attempts,nimena_v3_config.renewal_test_reminders from public,anon,authenticated;

create function nimena_v3_config.renewal_cycle(p_day date) returns date
language sql immutable strict set search_path='' as $$
 select make_date(extract(year from p_day)::int - case when extract(month from p_day)<7 then 1 else 0 end,7,1)
$$;
create function nimena_v3_config.generate_renewal_tests(p_period date,p_user uuid default null) returns integer
language plpgsql security definer set search_path='' as $$
declare n integer;
begin
 if p_period is null or p_period<>nimena_v3_config.renewal_cycle(p_period) then raise exception 'Invalid membership year'; end if;
 insert into nimena_v3_config.renewal_test_invoices(user_id,membership_number,member_name,grade,period_start,period_end,charge_code,rule_version,amount_minor,currency)
 select r.user_id,r.membership_number,r.name,r.grade,p_period,(p_period+interval '1 year - 1 day')::date,m.charge_code,m.rule_version,m.amount_minor,m.currency
 from nimena_v3_config.test_register r
 join nimena_v3_config.intake_cases c on c.id=r.case_id
 join nimena_v3_config.monetary_catalogue m on m.rule_version=c.rule_version and m.basis=r.grade and m.charge_code in ('B001','B002','B003','B004','B005')
 join nimena_v3_config.actors a on a.user_id=r.user_id and a.enabled
 join auth.users u on u.id=r.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now())
 where p_period>nimena_v3_config.renewal_cycle(r.effective_date) and m.amount_minor>0 and m.currency='NGN' and (p_user is null or r.user_id=p_user)
 on conflict(user_id,period_start) do nothing;
 get diagnostics n=row_count;return n;
end $$;
create function nimena_v3_config.renewal_daily_tests() returns integer
language plpgsql security definer set search_path='' as $$
declare today date:=(now() at time zone 'Africa/Lagos')::date; n integer;
begin
 n:=nimena_v3_config.generate_renewal_tests(nimena_v3_config.renewal_cycle(today),null);
 insert into nimena_v3_config.renewal_test_reminders(invoice_id,milestone)
 select i.id,x.days from nimena_v3_config.renewal_test_invoices i
 cross join lateral (select max(d) as days from unnest(array[0,7,30,60]) d where today-i.period_start>=d) x
 where x.days is not null and not exists(select 1 from nimena_v3_config.renewal_test_attempts a where a.invoice_id=i.id and a.state in ('verified','reversed'))
 on conflict do nothing;
 return n;
end $$;

create function public.v3_renewal_test_workspace(p_op text,p_invoice uuid default null,p_reference text default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); em text; finance boolean; inv nimena_v3_config.renewal_test_invoices%rowtype; att nimena_v3_config.renewal_test_attempts%rowtype; fresh boolean:=false; today date:=(now() at time zone 'Africa/Lagos')::date;
begin
 select lower(u.email) into em from auth.users u join nimena_v3_config.actors a on a.user_id=u.id and a.enabled where u.id=uid and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now());
 if em is null then return null; end if;
 finance:=coalesce(auth.jwt()->>'aal','')='aal2' and nimena_v3_config.office_current(uid,'finance');
 if p_op='generate_next' then
  if not exists(select 1 from nimena_v3_config.test_register r where r.user_id=uid) then return null; end if;
  return jsonb_build_object('generated',nimena_v3_config.generate_renewal_tests((nimena_v3_config.renewal_cycle(today)+interval '1 year')::date,uid));
 elsif p_op in ('list','finance_list') then
  if p_op='finance_list' and not finance then return null; end if;
  return jsonb_build_object('registered',exists(select 1 from nimena_v3_config.test_register r where r.user_id=uid),'invoices',coalesce((
  select jsonb_agg(z order by z.period_start desc,z.id) from (
    select i.id,i.membership_number,i.grade,i.period_start,i.period_end,i.charge_code,i.amount_minor,i.currency,i.created_at,
      coalesce(a.state,'outstanding') as state,a.reference,a.paid_at,
      (select max(milestone) from nimena_v3_config.renewal_test_reminders m where m.invoice_id=i.id) as reminder
    from nimena_v3_config.renewal_test_invoices i left join lateral
     (select t.state,t.reference,t.paid_at from nimena_v3_config.renewal_test_attempts t where t.invoice_id=i.id order by t.created_at desc,t.reference desc limit 1) a on true
    where (p_op='finance_list' and finance) or (p_op='list' and i.user_id=uid)
    order by i.period_start desc,i.id limit 500) z),'[]'::jsonb));
 elsif p_op='receipt' then
  select i.* into inv from nimena_v3_config.renewal_test_invoices i join nimena_v3_config.renewal_test_attempts a on a.invoice_id=i.id where a.reference=p_reference and a.state='verified' and (i.user_id=uid or finance);
  if not found then return null; end if;
  select * into att from nimena_v3_config.renewal_test_attempts where reference=p_reference;
  return jsonb_build_object('reference',att.reference,'receipt','R-'+att.reference,'amount_kobo',inv.amount_minor,'currency',inv.currency,'grade',inv.grade,'description','Annual subscription renewal (evaluation)','membership_number',inv.membership_number,'applicant_name',inv.member_name,'period_start',inv.period_start,'period_end',inv.period_end,'paid_at',att.paid_at);
 elsif p_op not in ('reserve','status') then return null; end if;
 select * into inv from nimena_v3_config.renewal_test_invoices where id=p_invoice and user_id=uid for update;
 if not found then return null; end if;
 if p_op='status' then
  select * into att from nimena_v3_config.renewal_test_attempts where invoice_id=inv.id and reference=p_reference;
  if not found then return null; end if;
 else
  select * into att from nimena_v3_config.renewal_test_attempts where invoice_id=inv.id and state in ('initializing','init_unknown','ready','verified','reversed') limit 1;
  if not found then
   insert into nimena_v3_config.renewal_test_attempts(reference,invoice_id,payer_email,state) values('NIMV3REN-'||replace(gen_random_uuid()::text,'-',''),inv.id,em,'initializing') returning * into att;
   fresh:=true;
  end if;
 end if;
 return jsonb_build_object('reference',att.reference,'invoice_id',inv.id,'payer_id',uid,'payer_email',att.payer_email,'state',att.state,'amount_minor',inv.amount_minor,'currency',inv.currency,'checkout_url',att.checkout_url,'fresh',fresh);
end $$;
create function public.v3_renewal_test_finish(p_reference text,p_url text) returns boolean
language plpgsql security definer set search_path='' as $$
begin
 if p_url is not null and p_url !~ '^https://checkout[.]paystack[.]com/[A-Za-z0-9_-]+$' then return false; end if;
 update nimena_v3_config.renewal_test_attempts set checkout_url=p_url,state=case when p_url is null then 'init_unknown' else 'ready' end,updated_at=now() where reference=p_reference and state='initializing';
 return found;
end $$;
create function public.v3_renewal_test_record(p_reference text,p_provider_id text,p_amount bigint,p_currency text,p_domain text,p_status text,p_email text,p_paid_at timestamptz) returns boolean
language plpgsql security definer set search_path='' as $$
declare inv nimena_v3_config.renewal_test_invoices%rowtype; att nimena_v3_config.renewal_test_attempts%rowtype; new_state text;
begin
 if p_domain is distinct from 'test' or p_provider_id is null or p_provider_id !~ '^[0-9]+$' or p_status is null or p_status not in ('success','failed','abandoned','reversed') or (p_status='success' and p_paid_at is null) then return false; end if;
 select i.* into inv from nimena_v3_config.renewal_test_invoices i join nimena_v3_config.renewal_test_attempts a on a.invoice_id=i.id where a.reference=p_reference for update of i;
 if not found then return false; end if;
 select * into att from nimena_v3_config.renewal_test_attempts where reference=p_reference for update;
 if inv.amount_minor is distinct from p_amount or inv.currency is distinct from p_currency or att.payer_email is distinct from lower(p_email) or (att.provider_id is not null and att.provider_id<>p_provider_id) then return false; end if;
 new_state:=case when p_status='success' then 'verified' else p_status end;
 if att.state=new_state then return true; end if;
 if att.state='reversed' or (att.state='verified' and new_state<>'reversed') then return false; end if;
 if new_state in ('verified','reversed') and exists(select 1 from nimena_v3_config.renewal_test_attempts a where a.invoice_id=inv.id and a.reference<>att.reference and a.state in ('initializing','init_unknown','ready','verified','reversed')) then return false; end if;
 update nimena_v3_config.renewal_test_attempts set state=new_state,provider_id=p_provider_id,paid_at=coalesce(p_paid_at,paid_at),updated_at=now() where reference=p_reference;
 return true;
end $$;
revoke all on function nimena_v3_config.renewal_cycle(date),nimena_v3_config.generate_renewal_tests(date,uuid),nimena_v3_config.renewal_daily_tests() from public,anon,authenticated;
revoke all on function public.v3_renewal_test_workspace(text,uuid,text),public.v3_renewal_test_finish(text,text),public.v3_renewal_test_record(text,text,bigint,text,text,text,text,timestamptz) from public,anon,authenticated;
grant execute on function public.v3_renewal_test_workspace(text,uuid,text) to authenticated;
grant execute on function public.v3_renewal_test_finish(text,text),public.v3_renewal_test_record(text,text,bigint,text,text,text,text,timestamptz) to service_role;
select cron.schedule('nimena-v3-subscription-sandbox-renewals','15 23 * * *','select nimena_v3_config.renewal_daily_tests()');
