
-- Sandbox fee invoices use configured but disabled tariffs. No real billing or clearance.
create table nimena_v2.case_fee_test_invoices(
 id uuid primary key default gen_random_uuid(),
 case_id uuid not null references nimena_v2.cases(id),
 case_version integer not null check(case_version>0),
 payer_id uuid not null references auth.users(id),
 payer_email text not null,
 grade text not null check(grade in ('student','graduate','associate','corporate','fellow')),
 kind text not null check(kind in ('application','admission')),
 tariff_id uuid not null references nimena_v2.tariffs(id),
 fee_code text not null,
 amount_kobo bigint not null check(amount_kobo>0),
 currency text not null default 'NGN' check(currency='NGN'),
 reference text not null unique default ('NIMFEETEST-'||replace(gen_random_uuid()::text,'-','')),
 state text not null default 'initializing' check(state in ('initializing','ready','initialization_unknown','failed','abandoned','verified','reversed')),
 checkout_url text, provider_id text unique, paid_at timestamptz, verified_at timestamptz, receipt_reference text unique,
 created_at timestamptz not null default now(),
 unique(case_id,kind),
 check(state<>'verified' or (receipt_reference is not null and provider_id is not null and paid_at is not null))
);
alter table nimena_v2.case_fee_test_invoices enable row level security;
revoke all on nimena_v2.case_fee_test_invoices from public,anon,authenticated;
create function nimena_v2.case_fee_test_tariff(p_grade text,p_kind text) returns nimena_v2.tariffs
language plpgsql stable set search_path='' as $$
declare t nimena_v2.tariffs%rowtype;code text;
begin
 if p_grade not in ('student','graduate','associate','corporate','fellow') or p_kind not in ('application','admission') then return null;end if;
 code:=case when p_grade='fellow' then case when p_kind='application' then 'A013' else 'A016/A006' end else case when p_kind='application' then 'PROVISIONAL_APPLICATION' else 'PROVISIONAL_ADMISSION' end end;
 select * into strict t from nimena_v2.tariffs where grade=p_grade and fee_code=code and not enabled and effective_from is null and currency='NGN' and amount_kobo>0 and timing=case when p_kind='application' then 'initial' else 'post_approval' end;
 return t;
 exception when no_data_found then return null;
end $$;
create function nimena_v2.case_fee_test_allowed(p_case uuid,p_version integer,p_kind text,p_stage text) returns boolean
language sql stable set search_path='' as $$
 select case when p_kind='application' then p_stage in ('draft','submitted','screening','committee_review','committee_chair','board_review','board_chair','national_chair','council','final_list','conditions') when p_kind='admission' then p_stage='conditions' and nimena_v2.has_clearance(p_case,p_version,'final_list') else false end;
$$;
create function nimena_v2.case_fee_test_workspace(p_case uuid,p_version integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; owner_access boolean; finance_access boolean;k text;t nimena_v2.tariffs%rowtype;i nimena_v2.case_fee_test_invoices%rowtype;out_json jsonb:='[]'::jsonb;
begin
 select * into c from nimena_v2.cases where id=p_case and version=p_version and test_only and discarded_at is null;
 if not found then raise exception 'Current controlled case required';end if;
 owner_access:=coalesce(c.applicant_id=actor and c.initiator_id=actor and c.intake='application',false);
 finance_access:=nimena_v2.can_finance_case(p_case,p_version);
 if not owner_access and not finance_access then raise exception 'Owned application or assigned Finance required';end if;
 if c.grade='honorary' then return '[]'::jsonb;end if;
 foreach k in array array['application','admission'] loop
 t:=nimena_v2.case_fee_test_tariff(c.grade,k);
 select * into i from nimena_v2.case_fee_test_invoices where case_id=c.id and kind=k;
 out_json:=out_json||jsonb_build_array(jsonb_build_object('kind',k,'fee_code',t.fee_code,'amount_kobo',t.amount_kobo,'can_checkout',owner_access and t.id is not null and coalesce(nimena_v2.case_fee_test_allowed(c.id,c.version,k,c.stage),false) and (i.id is null or i.grade=c.grade),'grade_changed',i.id is not null and i.grade<>c.grade,
 'invoice',case when i.id is not null then jsonb_build_object('reference',i.reference,'case_version',i.case_version,'grade',i.grade,'fee_code',i.fee_code,'amount_kobo',i.amount_kobo,'state',i.state,'receipt_reference',i.receipt_reference,'paid_at',i.paid_at,'verified_at',i.verified_at,'checkout_url',case when owner_access and i.grade=c.grade and i.state='ready' and nimena_v2.case_fee_test_allowed(c.id,c.version,k,c.stage) then i.checkout_url else null end) else null end));
 end loop;
 return out_json;
end $$;
create function nimena_v2.case_fee_test_reserve(p_case uuid,p_version integer,p_kind text) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor();c nimena_v2.cases%rowtype;t nimena_v2.tariffs%rowtype;i nimena_v2.case_fee_test_invoices%rowtype;mail text;fresh boolean:=false;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.applicant_id is distinct from actor or c.initiator_id<>actor or c.intake<>'application' or not c.test_only or c.discarded_at is not null or c.grade='honorary' or not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Owned controlled application required';end if;
 if not coalesce(nimena_v2.case_fee_test_allowed(c.id,c.version,p_kind,c.stage),false) then raise exception 'Fee not due at this stage';end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and enabled) then raise exception 'Live fee requires separate processing';end if;
 t:=nimena_v2.case_fee_test_tariff(c.grade,p_kind);
 if t.id is null then raise exception 'No configured sandbox tariff';end if;
 select * into i from nimena_v2.case_fee_test_invoices where case_id=c.id and kind=p_kind;
 if found then
 if i.grade<>c.grade or i.payer_id<>actor then raise exception 'Existing invoice needs Finance review after grade change';end if;
 else
 select email into mail from auth.users where id=actor;
 if mail is null then raise exception 'Verified payer email required';end if;
 insert into nimena_v2.case_fee_test_invoices(case_id,case_version,payer_id,payer_email,grade,kind,tariff_id,fee_code,amount_kobo,currency)
 values(c.id,c.version,actor,mail,c.grade,p_kind,t.id,t.fee_code,t.amount_kobo,t.currency) returning * into i;
 fresh:=true;
 end if;
 return jsonb_build_object('reference',i.reference,'amount_kobo',i.amount_kobo,'currency',i.currency,'email',i.payer_email,'state',i.state,'checkout_url',i.checkout_url,'fresh',fresh);
end $$;
create function nimena_v2.case_fee_test_finish_init(p_reference text,p_url text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if p_url is not null and p_url !~ '^https://checkout[.]paystack[.]com/[A-Za-z0-9_-]+$' then raise exception 'Invalid checkout URL';end if;
 update nimena_v2.case_fee_test_invoices set checkout_url=p_url,state=case when p_url is null then 'initialization_unknown' else 'ready' end where reference=p_reference and state='initializing';
 return found;
end $$;
create function nimena_v2.case_fee_test_record(p_reference text,p_provider_id text,p_amount bigint,p_currency text,p_domain text,p_status text,p_email text,p_paid_at timestamptz) returns boolean language plpgsql security definer set search_path='' as $$
declare i nimena_v2.case_fee_test_invoices%rowtype;
begin
 select * into i from nimena_v2.case_fee_test_invoices where reference=p_reference for update;
 if not found then return false;end if;
 if p_domain is distinct from 'test' or p_amount is distinct from i.amount_kobo or p_currency is distinct from i.currency or lower(p_email) is distinct from lower(i.payer_email) or coalesce(p_provider_id,'') !~ '^[0-9]+$' or (i.provider_id is not null and i.provider_id<>p_provider_id) then raise exception 'Case fee verification mismatch';end if;
 if p_status='reversed' then
 update nimena_v2.case_fee_test_invoices set state='reversed',provider_id=p_provider_id,verified_at=now() where id=i.id;
 return true;
 elsif p_status='success' then
 if p_paid_at is null or i.state='reversed' then return false;end if;
 if i.state='verified' then return true;end if;
 update nimena_v2.case_fee_test_invoices set state='verified',provider_id=p_provider_id,paid_at=p_paid_at,verified_at=now(),receipt_reference='NIM-FEE-TEST-RCT-'||replace(i.id::text,'-','') where id=i.id;
 return true;
 elsif p_status in ('failed','abandoned') then
 if i.state in ('verified','reversed') then return false;end if;
 update nimena_v2.case_fee_test_invoices set state=p_status,provider_id=p_provider_id,verified_at=now() where id=i.id;
 return true;
 end if;
 return false;
end $$;
create function public.v2_case_fee_test_workspace(p_case uuid,p_version integer) returns jsonb language sql stable security invoker set search_path='' as $$select nimena_v2.case_fee_test_workspace(p_case,p_version)$$;
create function public.v2_case_fee_test_reserve(p_case uuid,p_version integer,p_kind text) returns jsonb language sql security invoker set search_path='' as $$select nimena_v2.case_fee_test_reserve(p_case,p_version,p_kind)$$;
create function public.v2_case_fee_test_finish_init(p_reference text,p_url text) returns boolean language sql security invoker set search_path='' as $$select nimena_v2.case_fee_test_finish_init(p_reference,p_url)$$;
create function public.v2_case_fee_test_record(p_reference text,p_provider_id text,p_amount bigint,p_currency text,p_domain text,p_status text,p_email text,p_paid_at timestamptz) returns boolean language sql security invoker set search_path='' as $$select nimena_v2.case_fee_test_record(p_reference,p_provider_id,p_amount,p_currency,p_domain,p_status,p_email,p_paid_at)$$;
revoke all on function nimena_v2.case_fee_test_tariff(text,text),nimena_v2.case_fee_test_allowed(uuid,integer,text,text),nimena_v2.case_fee_test_workspace(uuid,integer),public.v2_case_fee_test_workspace(uuid,integer),nimena_v2.case_fee_test_reserve(uuid,integer,text),public.v2_case_fee_test_reserve(uuid,integer,text),nimena_v2.case_fee_test_finish_init(text,text),public.v2_case_fee_test_finish_init(text,text),nimena_v2.case_fee_test_record(text,text,bigint,text,text,text,text,timestamptz),public.v2_case_fee_test_record(text,text,bigint,text,text,text,text,timestamptz) from public,anon,authenticated;
grant execute on function nimena_v2.case_fee_test_workspace(uuid,integer),public.v2_case_fee_test_workspace(uuid,integer),nimena_v2.case_fee_test_reserve(uuid,integer,text),public.v2_case_fee_test_reserve(uuid,integer,text) to authenticated;
grant execute on function nimena_v2.case_fee_test_finish_init(text,text),public.v2_case_fee_test_finish_init(text,text),nimena_v2.case_fee_test_record(text,text,bigint,text,text,text,text,timestamptz),public.v2_case_fee_test_record(text,text,bigint,text,text,text,text,timestamptz) to service_role;
notify pgrst,'reload schema';
