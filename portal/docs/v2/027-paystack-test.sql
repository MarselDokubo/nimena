create table nimena_v2.paystack_test_payments (
 id uuid primary key default gen_random_uuid(),case_id uuid not null references nimena_v2.cases(id),payer_id uuid not null references auth.users(id),case_version integer not null,
 reference text not null unique default ('NIMTEST-'||replace(gen_random_uuid()::text,'-','')),amount_kobo bigint not null default 10000 check(amount_kobo=10000),currency text not null default 'NGN' check(currency='NGN'),
 state text not null default 'initializing' check(state in ('initializing','ready','initialization_failed','verified','reversed')),
 checkout_url text,provider_id text unique,paid_at timestamptz,verified_at timestamptz,created_at timestamptz not null default now(),
 foreign key(case_id,case_version) references nimena_v2.versions(case_id,version),
 check(state<>'verified' or (provider_id is not null and paid_at is not null and verified_at is not null))
);
alter table nimena_v2.paystack_test_payments enable row level security;
revoke all on nimena_v2.paystack_test_payments from public,anon,authenticated;
create unique index one_current_paystack_test on nimena_v2.paystack_test_payments(case_id,case_version) where state in ('initializing','ready','verified');
create function nimena_v2.paystack_test_reserve(p_case uuid,p_version integer) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; r nimena_v2.paystack_test_payments%rowtype; address text; fresh boolean:=false;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.initiator_id<>actor or c.applicant_id is distinct from actor or not c.test_only or c.discarded_at is not null or c.stage not in ('draft','submitted','screening','committee_review','committee_chair','national_chair','council','final_list','conditions','active') or not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Owned controlled application required';end if;
 select email into address from auth.users where id=actor;
 if address is null then raise exception 'Verified email required';end if;
 select * into r from nimena_v2.paystack_test_payments where case_id=c.id and case_version=c.version and state in ('initializing','ready','verified') for update;
 if not found then
 insert into nimena_v2.paystack_test_payments(case_id,payer_id,case_version) values(c.id,actor,c.version) returning * into r;fresh:=true;
 end if;
 return jsonb_build_object('reference',r.reference,'amount_kobo',r.amount_kobo,'currency',r.currency,'email',address,'state',r.state,'checkout_url',r.checkout_url,'fresh',fresh);
end $$;
create function nimena_v2.paystack_test_status(p_case uuid,p_version integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); r nimena_v2.paystack_test_payments%rowtype;
begin
 if not exists(select 1 from nimena_v2.cases c where c.id=p_case and c.version=p_version and c.initiator_id=actor and c.applicant_id=actor and c.test_only and c.discarded_at is null) then raise exception 'Owned current test case required';end if;
 select * into r from nimena_v2.paystack_test_payments where case_id=p_case and case_version=p_version and payer_id=actor order by created_at desc limit 1;
 if not found then return null;end if;
 return jsonb_build_object('reference',r.reference,'amount_kobo',r.amount_kobo,'currency',r.currency,'state',r.state,'paid_at',r.paid_at,'verified_at',r.verified_at);
end $$;
create function nimena_v2.paystack_test_finish_init(p_reference text,p_url text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if p_url is not null and (length(p_url)>2048 or p_url !~ '^https://checkout[.]paystack[.]com/[A-Za-z0-9_-]+$') then raise exception 'Invalid checkout URL';end if;
 update nimena_v2.paystack_test_payments set state=case when p_url is null then 'initialization_failed' else 'ready' end,checkout_url=p_url where reference=p_reference and state='initializing';
 return found;
end $$;
create function nimena_v2.paystack_test_record(p_reference text,p_provider_id text,p_amount bigint,p_currency text,p_domain text,p_status text,p_email text,p_paid_at timestamptz) returns boolean language plpgsql security definer set search_path='' as $$
declare r nimena_v2.paystack_test_payments%rowtype; address text;
begin
 select * into r from nimena_v2.paystack_test_payments where reference=p_reference for update;
 if not found then return false;end if;
 select email into address from auth.users where id=r.payer_id;
 if p_domain is distinct from 'test' or p_currency is distinct from r.currency or p_amount is distinct from r.amount_kobo or lower(p_email) is distinct from lower(address) or coalesce(p_provider_id,'') !~ '^[0-9]{1,30}$' then raise exception 'Payment verification mismatch';end if;
 if p_status='reversed' then
 if r.provider_id=p_provider_id and r.state='verified' then update nimena_v2.paystack_test_payments set state='reversed' where id=r.id;end if;
 return true;
 end if;
 if p_status is distinct from 'success' or p_paid_at is null or p_paid_at>now()+interval '5 minutes' or p_paid_at<r.created_at-interval '5 minutes' then return false;end if;
 if r.state='verified' then return r.provider_id=p_provider_id;end if;
 if r.state='reversed' then return false;end if;
 update nimena_v2.paystack_test_payments set state='verified',provider_id=p_provider_id,paid_at=p_paid_at,verified_at=now() where id=r.id;
 return true;
end $$;
create function public.v2_paystack_test_reserve(p_case uuid,p_version integer) returns jsonb language sql security invoker set search_path='' as $$ select nimena_v2.paystack_test_reserve(p_case,p_version) $$;
create function public.v2_paystack_test_status(p_case uuid,p_version integer) returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.paystack_test_status(p_case,p_version) $$;
create function public.v2_paystack_test_finish_init(p_reference text,p_url text) returns boolean language sql security invoker set search_path='' as $$ select nimena_v2.paystack_test_finish_init(p_reference,p_url) $$;
create function public.v2_paystack_test_record(p_reference text,p_provider_id text,p_amount bigint,p_currency text,p_domain text,p_status text,p_email text,p_paid_at timestamptz) returns boolean language sql security invoker set search_path='' as $$ select nimena_v2.paystack_test_record(p_reference,p_provider_id,p_amount,p_currency,p_domain,p_status,p_email,p_paid_at) $$;
revoke all on function nimena_v2.paystack_test_reserve(uuid,integer),nimena_v2.paystack_test_status(uuid,integer),public.v2_paystack_test_reserve(uuid,integer),public.v2_paystack_test_status(uuid,integer) from public,anon,authenticated;
grant execute on function nimena_v2.paystack_test_reserve(uuid,integer),nimena_v2.paystack_test_status(uuid,integer),public.v2_paystack_test_reserve(uuid,integer),public.v2_paystack_test_status(uuid,integer) to authenticated;
revoke all on function nimena_v2.paystack_test_finish_init(text,text),nimena_v2.paystack_test_record(text,text,bigint,text,text,text,text,timestamptz),public.v2_paystack_test_finish_init(text,text),public.v2_paystack_test_record(text,text,bigint,text,text,text,text,timestamptz) from public,anon,authenticated;
grant execute on function nimena_v2.paystack_test_finish_init(text,text),nimena_v2.paystack_test_record(text,text,bigint,text,text,text,text,timestamptz),public.v2_paystack_test_finish_init(text,text),public.v2_paystack_test_record(text,text,bigint,text,text,text,text,timestamptz) to service_role;
notify pgrst,'reload schema';