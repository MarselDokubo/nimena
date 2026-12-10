
-- Sandbox annual subscription invoices. Never update official dues, directory or membership clearance.
create table nimena_v2.subscription_test_invoices(
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id),
 case_id uuid not null references nimena_v2.cases(id),
 policy_id uuid not null references nimena_v2.subscription_policies(id),
 period_start date not null, period_end date not null, due_date date not null,
 membership_number text not null, grade text not null,
 amount_kobo bigint not null check(amount_kobo>0),
 currency text not null default 'NGN' check(currency='NGN'),
 reference text not null unique default ('NIMSUBTEST-'||replace(gen_random_uuid()::text,'-','')),
 payer_email text not null,
 state text not null default 'initializing' check(state in ('initializing','ready','initialization_unknown','failed','abandoned','verified','reversed')),
 checkout_url text, provider_id text unique, paid_at timestamptz, verified_at timestamptz,
 receipt_reference text unique,
 created_at timestamptz not null default now(),
 unique(user_id,period_start),
 check(period_end=(period_start+interval '1 year')::date-1),
 check(extract(month from period_start)=7 and extract(day from period_start)=1),
 check(state<>'verified' or (receipt_reference is not null and provider_id is not null and paid_at is not null))
);
alter table nimena_v2.subscription_test_invoices enable row level security;
revoke all on nimena_v2.subscription_test_invoices from public,anon,authenticated;
create function nimena_v2.subscription_test_reserve() returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor();m nimena_v2.register%rowtype;p nimena_v2.subscription_policies%rowtype;i nimena_v2.subscription_test_invoices%rowtype;q jsonb;d date:=(now() at time zone 'Africa/Lagos')::date;y integer;fresh boolean:=false;mail text;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'MFA required';end if;
 select r.* into m from nimena_v2.register r join nimena_v2.cases c on c.id=r.case_id where r.user_id=actor and c.test_only and c.stage='active' and c.applicant_id=actor and r.effective_date<=d and r.membership_number like 'TEST-V2-%' for update of r;
 if not found then raise exception 'Activated fictional test membership required';end if;
 y:=extract(year from d)::integer-case when extract(month from d)<7 then 1 else 0 end;
 select * into i from nimena_v2.subscription_test_invoices where user_id=actor and period_start=make_date(y,7,1);
 if not found then
 select * into p from nimena_v2.subscription_policies order by version desc limit 1;
 q:=nimena_v2.subscription_quote(p.id,m.grade,m.effective_date,y);
 if q->>'status'<>'estimate' or coalesce((q->>'amount_kobo')::bigint,0)<=0 then raise exception 'No applicable sandbox rate';end if;
 select email into mail from auth.users where id=actor;
 if mail is null then raise exception 'Verified payer email required';end if;
 insert into nimena_v2.subscription_test_invoices(user_id,case_id,policy_id,period_start,period_end,due_date,membership_number,grade,amount_kobo,payer_email)
 values(actor,m.case_id,p.id,(q->>'period_start')::date,(q->>'period_end')::date,(q->>'due_date')::date,m.membership_number,m.grade,(q->>'amount_kobo')::bigint,mail) returning * into i;
 fresh:=true;
 end if;
 return jsonb_build_object('reference',i.reference,'amount_kobo',i.amount_kobo,'currency',i.currency,'email',i.payer_email,'state',i.state,'checkout_url',i.checkout_url,'fresh',fresh);
end $$;
create function nimena_v2.subscription_test_status(p_reference text default null) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor();
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'MFA required';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('reference',i.reference,'amount_kobo',i.amount_kobo,'state',i.state,'period_start',i.period_start,'period_end',i.period_end,'due_date',i.due_date,'grade',i.grade,'membership_number',i.membership_number,'receipt_reference',i.receipt_reference,'paid_at',i.paid_at,'verified_at',i.verified_at,'checkout_url',case when i.state='ready' then i.checkout_url else null end) order by i.period_start desc) from nimena_v2.subscription_test_invoices i where i.user_id=actor and (p_reference is null or i.reference=p_reference)),'[]'::jsonb);
end $$;
create function nimena_v2.subscription_test_finance() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor();
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' or not (nimena_v2.honorary_staff(actor,'finance') or nimena_v2.honorary_staff(actor,'auditor')) then raise exception 'Authorized Finance or Auditor MFA required';end if;
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select reference,membership_number,grade,period_start,period_end,amount_kobo,state,receipt_reference,paid_at,verified_at,created_at from nimena_v2.subscription_test_invoices order by created_at desc limit 200)x),'[]'::jsonb);
end $$;
create function nimena_v2.subscription_test_finish_init(p_reference text,p_url text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if p_url is not null and p_url !~ '^https://checkout[.]paystack[.]com/[A-Za-z0-9_-]+$' then raise exception 'Invalid checkout URL';end if;
 update nimena_v2.subscription_test_invoices set checkout_url=p_url,state=case when p_url is null then 'initialization_unknown' else 'ready' end where reference=p_reference and state='initializing';
 return found;
end $$;
create function nimena_v2.subscription_test_record(p_reference text,p_provider_id text,p_amount bigint,p_currency text,p_domain text,p_status text,p_email text,p_paid_at timestamptz) returns boolean language plpgsql security definer set search_path='' as $$
declare i nimena_v2.subscription_test_invoices%rowtype;
begin
 select * into i from nimena_v2.subscription_test_invoices where reference=p_reference for update;
 if not found then return false;end if;
 if p_domain is distinct from 'test' or p_amount is distinct from i.amount_kobo or p_currency is distinct from i.currency or lower(p_email) is distinct from lower(i.payer_email) or coalesce(p_provider_id,'') !~ '^[0-9]+$' or (i.provider_id is not null and i.provider_id<>p_provider_id) then raise exception 'Subscription payment verification mismatch';end if;
 if p_status='reversed' then
 update nimena_v2.subscription_test_invoices set state='reversed',provider_id=p_provider_id,verified_at=now() where id=i.id;
 return true;
 elsif p_status='success' then
 if p_paid_at is null or i.state='reversed' then return false;end if;
 if i.state='verified' then return true;end if;
 update nimena_v2.subscription_test_invoices set state='verified',provider_id=p_provider_id,paid_at=p_paid_at,verified_at=now(),receipt_reference='NIM-SUB-TEST-RCT-'||replace(i.id::text,'-','') where id=i.id;
 return true;
 elsif p_status in ('failed','abandoned') then
 if i.state in ('verified','reversed') then return false;end if;
 update nimena_v2.subscription_test_invoices set state=p_status,provider_id=p_provider_id,verified_at=now() where id=i.id;
 return true;
 end if;
 return false;
end $$;
create function public.v2_subscription_test_reserve() returns jsonb language sql security invoker set search_path='' as $$ select nimena_v2.subscription_test_reserve() $$;
create function public.v2_subscription_test_status(p_reference text default null) returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.subscription_test_status(p_reference) $$;
create function public.v2_subscription_test_finance() returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.subscription_test_finance() $$;
create function public.v2_subscription_test_finish_init(p_reference text,p_url text) returns boolean language sql security invoker set search_path='' as $$ select nimena_v2.subscription_test_finish_init(p_reference,p_url) $$;
create function public.v2_subscription_test_record(p_reference text,p_provider_id text,p_amount bigint,p_currency text,p_domain text,p_status text,p_email text,p_paid_at timestamptz) returns boolean language sql security invoker set search_path='' as $$ select nimena_v2.subscription_test_record(p_reference,p_provider_id,p_amount,p_currency,p_domain,p_status,p_email,p_paid_at) $$;
revoke all on function nimena_v2.subscription_test_reserve(),public.v2_subscription_test_reserve(),nimena_v2.subscription_test_status(text),public.v2_subscription_test_status(text),nimena_v2.subscription_test_finance(),public.v2_subscription_test_finance(),nimena_v2.subscription_test_finish_init(text,text),public.v2_subscription_test_finish_init(text,text),nimena_v2.subscription_test_record(text,text,bigint,text,text,text,text,timestamptz),public.v2_subscription_test_record(text,text,bigint,text,text,text,text,timestamptz) from public,anon,authenticated;
grant execute on function nimena_v2.subscription_test_reserve(),public.v2_subscription_test_reserve(),nimena_v2.subscription_test_status(text),public.v2_subscription_test_status(text),nimena_v2.subscription_test_finance(),public.v2_subscription_test_finance() to authenticated;
grant execute on function nimena_v2.subscription_test_finish_init(text,text),public.v2_subscription_test_finish_init(text,text),nimena_v2.subscription_test_record(text,text,bigint,text,text,text,text,timestamptz),public.v2_subscription_test_record(text,text,bigint,text,text,text,text,timestamptz) to service_role;
notify pgrst,'reload schema';
