
-- Evaluation-only classification, currency and standing; never changes the professional grade.
alter table nimena_v3_config.renewal_test_invoices drop constraint renewal_test_invoices_currency_check;
alter table nimena_v3_config.renewal_test_invoices add constraint renewal_test_invoices_currency_check check(currency in ('NGN','USD'));
create table nimena_v3_config.renewal_classification_tests (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id),
 grade text not null check(grade in ('fellow','corporate')),
 period_start date not null check(extract(month from period_start)=7 and extract(day from period_start)=1),
 category text not null check(category in ('domestic','retired','overseas')),
 evidence_reference text not null check(length(btrim(evidence_reference)) between 5 and 2000),
 state text not null default 'pending' check(state in ('pending','approved','declined')),
 created_at timestamptz not null default now(),
 decided_by uuid references auth.users(id), decided_at timestamptz, authority_reference text, decision_reason text,
 check((state='pending' and decided_by is null and decided_at is null) or (state<>'pending' and decided_by is not null and decided_at is not null and length(btrim(authority_reference))>=5 and length(btrim(decision_reason))>=5))
);
create unique index renewal_class_one_active on nimena_v3_config.renewal_classification_tests(user_id,period_start) where state in ('pending','approved');
create table nimena_v3_config.renewal_standing_tests (
 id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id),
 result text not null check(result in ('review_required','evaluation_clear','evaluation_not_clear')),
 source_reference text not null check(length(btrim(source_reference)) between 5 and 2000),
 reason text not null check(length(btrim(reason)) between 5 and 2000),
 reviewed_by uuid not null references auth.users(id),reviewed_at timestamptz not null default now()
);
create table nimena_v3_config.renewal_release_requests (
 id uuid primary key default gen_random_uuid(), requested_by uuid not null references auth.users(id),
 requested_at timestamptz not null default now(), authority_reference text not null check(length(btrim(authority_reference)) between 5 and 2000),
 commencement_on date not null, merchant_reference text not null check(length(btrim(merchant_reference)) between 5 and 2000),
 standing_reference text not null check(length(btrim(standing_reference)) between 5 and 2000),
 channel_reference text not null check(length(btrim(channel_reference)) between 5 and 2000),
 status text not null default 'requested' check(status in ('requested','reviewed_not_activated','declined')),
 reviewed_by uuid references auth.users(id),reviewed_at timestamptz, review_reason text
);
alter table nimena_v3_config.renewal_classification_tests enable row level security;
alter table nimena_v3_config.renewal_standing_tests enable row level security;
alter table nimena_v3_config.renewal_release_requests enable row level security;
revoke all on nimena_v3_config.renewal_classification_tests,nimena_v3_config.renewal_standing_tests,nimena_v3_config.renewal_release_requests from public,anon,authenticated;

create or replace function nimena_v3_config.generate_renewal_tests(p_period date,p_user uuid default null) returns integer
language plpgsql security definer set search_path='' as $$
declare n integer;
begin
 if p_period is null or p_period<>nimena_v3_config.renewal_cycle(p_period) then raise exception 'Invalid membership year';end if;
 -- Serialize classification decisions and invoice generation per membership cycle.
 perform pg_advisory_xact_lock(hashtext('nimena-v3-renewal'),(p_period-date '2000-01-01'));
 insert into nimena_v3_config.renewal_test_invoices(user_id,membership_number,member_name,grade,period_start,period_end,charge_code,rule_version,amount_minor,currency)
 select r.user_id,r.membership_number,r.name,r.grade,p_period,(p_period+interval '1 year - 1 day')::date,m.charge_code,m.rule_version,m.amount_minor,m.currency
 from nimena_v3_config.test_register r
 join nimena_v3_config.intake_cases c on c.id=r.case_id
 left join nimena_v3_config.renewal_classification_tests x on x.user_id=r.user_id and x.period_start=p_period and x.state='approved' and x.grade=r.grade
 join nimena_v3_config.monetary_catalogue m on m.rule_version=c.rule_version and m.basis=case when x.category in ('retired','overseas') then x.category||'_'||r.grade else r.grade end and m.charge_code in ('B001','B002','B003','B004','B005','B006','B007','B008','B009')
 join nimena_v3_config.actors a on a.user_id=r.user_id and a.enabled
 join auth.users u on u.id=r.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now())
 where p_period>nimena_v3_config.renewal_cycle(r.effective_date) and m.amount_minor>0 and m.currency in ('NGN','USD') and (p_user is null or r.user_id=p_user)
 and not exists(select 1 from nimena_v3_config.renewal_classification_tests t where t.user_id=r.user_id and t.period_start=p_period and (t.state='pending' or (t.state='approved' and t.grade<>r.grade)))
 on conflict(user_id,period_start) do nothing;
 get diagnostics n=row_count;return n;
end $$;

create function nimena_v3_config.renewal_standing_test(p_user uuid) returns jsonb
language sql stable set search_path='' as $$
 with r as (select * from nimena_v3_config.test_register where user_id=p_user),
 cycle as (select nimena_v3_config.renewal_cycle((now() at time zone 'Africa/Lagos')::date) as start_on),
 debts as (
 select i.currency,sum(i.amount_minor) as total_minor,
 coalesce(sum(i.amount_minor) filter(where exists(select 1 from nimena_v3_config.renewal_test_attempts a where a.invoice_id=i.id and a.state='verified')),0) as paid_minor
 from nimena_v3_config.renewal_test_invoices i,cycle c where i.user_id=p_user and i.period_start<=c.start_on group by i.currency
 ),
 last_review as (select result,source_reference,reason,reviewed_at from nimena_v3_config.renewal_standing_tests where user_id=p_user order by reviewed_at desc,id desc limit 1)
 select jsonb_build_object('registered',exists(select 1 from r),'membership_number',(select membership_number from r),'grade',(select grade from r),
 'period_start',(select start_on from cycle),'as_of',now(),
 'dues_state',case when not exists(select 1 from r) then 'not_registered'
 when exists(select 1 from debts where total_minor>paid_minor) then 'outstanding'
 when exists(select 1 from r,cycle where nimena_v3_config.renewal_cycle(r.effective_date)>=cycle.start_on) then 'admission_year'
 when not exists(select 1 from nimena_v3_config.renewal_test_invoices i,cycle where i.user_id=p_user and i.period_start=cycle.start_on) then 'invoice_missing'
 else 'recorded_dues_settled' end,
 'balances',coalesce((select jsonb_agg(jsonb_build_object('currency',currency,'total_minor',total_minor,'paid_minor',paid_minor,'outstanding_minor',total_minor-paid_minor)) from debts),'[]'::jsonb),
 'review',(select to_jsonb(last_review) from last_review),'official_standing','not_determined')
$$;

create function public.v3_renewal_policy_test(p_op text,p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); finance boolean; admin boolean; r nimena_v3_config.test_register%rowtype; c nimena_v3_config.renewal_classification_tests%rowtype; rel nimena_v3_config.renewal_release_requests%rowtype; yr date; target uuid; cat text; evidence text; authref text; reason text; result text; today date:=(now() at time zone 'Africa/Lagos')::date;
begin
 if not exists(select 1 from auth.users u join nimena_v3_config.actors a on a.user_id=u.id and a.enabled where u.id=uid and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now())) then return null;end if;
 finance:=coalesce(auth.jwt()->>'aal','')='aal2' and nimena_v3_config.office_current(uid,'finance');
 admin:=coalesce(auth.jwt()->>'aal','')='aal2' and exists(select 1 from nimena_v3_config.actors a where a.user_id=uid and a.role='admin' and a.enabled);
 yr:=(nimena_v3_config.renewal_cycle(today)+interval '1 year')::date;
 if p_op='member' then
 return jsonb_build_object('standing',nimena_v3_config.renewal_standing_test(uid),'next_period',yr,'next_invoice_exists',exists(select 1 from nimena_v3_config.renewal_test_invoices where user_id=uid and period_start=yr),'classifications',coalesce((select jsonb_agg(to_jsonb(x) - 'user_id' - 'decided_by' order by created_at desc) from nimena_v3_config.renewal_classification_tests x where x.user_id=uid),'[]'::jsonb));
 elsif p_op='finance' and finance then
 return jsonb_build_object('members',coalesce((select jsonb_agg(nimena_v3_config.renewal_standing_test(x.user_id)||jsonb_build_object('user_id',x.user_id)) from (select user_id from nimena_v3_config.test_register order by membership_number limit 500) x),'[]'::jsonb),
 'classifications',coalesce((select jsonb_agg(to_jsonb(x)||jsonb_build_object('membership_number',r.membership_number) order by x.created_at desc) from (select * from nimena_v3_config.renewal_classification_tests order by created_at desc limit 500) x join nimena_v3_config.test_register r on r.user_id=x.user_id),'[]'::jsonb));
 elsif p_op='release' and (finance or admin) then
 return jsonb_build_object('live_enabled',false,'usd_merchant_verified',exists(select 1 from nimena_v3_config.renewal_test_attempts a join nimena_v3_config.renewal_test_invoices i on i.id=a.invoice_id where i.currency='USD' and a.state='verified'),'requests',coalesce((select jsonb_agg(to_jsonb(x) order by requested_at desc) from (select * from nimena_v3_config.renewal_release_requests order by requested_at desc limit 100) x),'[]'::jsonb));
 elsif p_op='request_classification' then
 select * into r from nimena_v3_config.test_register where user_id=uid;
 cat:=p->>'category';evidence:=btrim(p->>'evidence_reference');
 if not found or r.grade not in ('fellow','corporate') or cat is null or cat not in ('domestic','retired','overseas') or evidence is null or length(evidence) not between 5 and 2000 or yr<=nimena_v3_config.renewal_cycle(r.effective_date) then return null;end if;
 perform pg_advisory_xact_lock(hashtext('nimena-v3-renewal'),(yr-date '2000-01-01'));
 if exists(select 1 from nimena_v3_config.renewal_test_invoices where user_id=uid and period_start=yr) then return jsonb_build_object('state','invoice_exists');end if;
 insert into nimena_v3_config.renewal_classification_tests(user_id,grade,period_start,category,evidence_reference) values(uid,r.grade,yr,cat,evidence) on conflict do nothing;
 if not found then return jsonb_build_object('state','classification_exists');end if;
 return jsonb_build_object('state','requested');
 elsif p_op='decide_classification' and finance then
 target:=(p->>'id')::uuid; result:=p->>'decision';authref:=btrim(p->>'authority_reference');reason:=btrim(p->>'reason');
 if result is null or result not in ('approved','declined') or authref is null or reason is null or length(authref) not between 5 and 2000 or length(reason) not between 5 and 2000 then return null;end if;
 select * into c from nimena_v3_config.renewal_classification_tests where id=target;
 if not found or c.user_id=uid then return null;end if;
 perform pg_advisory_xact_lock(hashtext('nimena-v3-renewal'),(c.period_start-date '2000-01-01'));
 if exists(select 1 from nimena_v3_config.renewal_test_invoices where user_id=c.user_id and period_start=c.period_start) or not exists(select 1 from nimena_v3_config.test_register where user_id=c.user_id and grade=c.grade) then return null;end if;
 update nimena_v3_config.renewal_classification_tests set state=result,decided_by=uid,decided_at=now(),authority_reference=authref,decision_reason=reason where id=target and state='pending';
 if not found then return null;end if;
 return jsonb_build_object('state',result);
 elsif p_op='record_standing' and finance then
 target:=(p->>'user_id')::uuid;result:=p->>'result';evidence:=btrim(p->>'source_reference');reason:=btrim(p->>'reason');
 if target=uid or result is null or result not in ('review_required','evaluation_clear','evaluation_not_clear') or evidence is null or reason is null or length(evidence) not between 5 and 2000 or length(reason) not between 5 and 2000 or not exists(select 1 from nimena_v3_config.test_register where user_id=target) then return null;end if;
 if result='evaluation_clear' and nimena_v3_config.renewal_standing_test(target)->>'dues_state' not in ('recorded_dues_settled','admission_year') then return jsonb_build_object('state','dues_unresolved');end if;
 insert into nimena_v3_config.renewal_standing_tests(user_id,result,source_reference,reason,reviewed_by) values(target,result,evidence,reason,uid);
 return jsonb_build_object('state','recorded');
 elsif p_op='request_release' and finance then
 insert into nimena_v3_config.renewal_release_requests(requested_by,authority_reference,commencement_on,merchant_reference,standing_reference,channel_reference)
 values(uid,btrim(p->>'authority_reference'),(p->>'commencement_on')::date,btrim(p->>'merchant_reference'),btrim(p->>'standing_reference'),btrim(p->>'channel_reference'));
 return jsonb_build_object('state','requested');
 elsif p_op='review_release' and admin then
 target:=(p->>'id')::uuid;result:=p->>'decision';reason:=btrim(p->>'reason');
 if result is null or result not in ('reviewed_not_activated','declined') or reason is null or length(reason) not between 5 and 2000 then return null;end if;
 update nimena_v3_config.renewal_release_requests set status=result,reviewed_by=uid,reviewed_at=now(),review_reason=reason where id=target and requested_by<>uid and status='requested';
 if not found then return null;end if;
 return jsonb_build_object('state',result);
 end if;
 return null;
end $$;
revoke all on function nimena_v3_config.renewal_standing_test(uuid),public.v3_renewal_policy_test(text,jsonb) from public,anon,authenticated;
grant execute on function public.v3_renewal_policy_test(text,jsonb) to authenticated;
