-- Staged 027; no live money. One unresolved checkout per exact case/revision/fee.
begin;
alter table nimena_v3_config.payment_test_attempts alter column payer_id drop not null,add column guest_request_id uuid references nimena_v3_config.benefactor_requests(id),
 add constraint v3_test_payer_exclusive check((payer_id is null)<>(guest_request_id is null));
drop index nimena_v3_config.v3_test_one_active_fee;
create unique index v3_test_one_active_fee on nimena_v3_config.payment_test_attempts(case_id,case_revision,charge_code) where state in ('initializing','ready','init_unknown');
create table nimena_v3_config.guest_payment_access(
 request_id uuid primary key references nimena_v3_config.benefactor_requests(id),otp_hash text,otp_until timestamptz,otp_sent timestamptz,
 sends int not null default 0,attempts int not null default 0,session_hash text unique,session_until timestamptz);
create table nimena_v3_config.guest_payment_events(
 id bigint generated always as identity primary key,request_id uuid not null references nimena_v3_config.benefactor_requests(id),
 reference text not null references nimena_v3_config.payment_test_attempts(reference),event text not null,recorded_at timestamptz not null default now());
alter table nimena_v3_config.guest_payment_access enable row level security;
alter table nimena_v3_config.guest_payment_events enable row level security;
revoke all on nimena_v3_config.guest_payment_access,nimena_v3_config.guest_payment_events from public,anon,authenticated,service_role;
create function nimena_v3_config.test_paid_total(p_case uuid,p_rev int,p_code text) returns bigint language sql stable set search_path='' as $$
select coalesce(sum(x.amount_minor),0)::bigint from nimena_v3_config.payment_test_attempts x where x.case_id=p_case and x.case_revision=p_rev and x.charge_code=p_code and x.state='verified' and x.provider_id is not null and x.paid_at is not null and x.currency='NGN';
$$;
create function nimena_v3_config.test_fee_transactions(p_case uuid,p_rev int,p_code text) returns jsonb language sql stable set search_path='' as $$
select coalesce(jsonb_agg(jsonb_build_object('reference',x.reference,'amount_minor',x.amount_minor,'provider_id',x.provider_id,'paid_at',x.paid_at,'payer_kind',case when x.guest_request_id is null then 'applicant' else 'benefactor' end) order by x.reference),'[]'::jsonb)
from nimena_v3_config.payment_test_attempts x where x.case_id=p_case and x.case_revision=p_rev and x.charge_code=p_code and x.state='verified' and x.provider_id is not null and x.paid_at is not null;
$$;
create or replace function nimena_v3_config.payment_test_clear(p_case uuid) returns boolean language sql stable set search_path='' as $$
select coalesce((select c.grade='honorary' or exists(select 1 from nimena_v3_config.monetary_catalogue t where t.rule_version=c.rule_version and t.charge_code=(nimena_v3_config.classified_test_codes(c.id))[1] and t.currency='NGN' and t.amount_minor>0
 and nimena_v3_config.test_paid_total(c.id,c.revision,t.charge_code)=t.amount_minor)
 from nimena_v3_config.intake_cases c where c.id=p_case and c.state='test_ready' and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing'))),false);
$$;

create or replace function nimena_v3_config.test_payment_packet(p_case uuid) returns jsonb language sql stable set search_path='' as $$
select coalesce(jsonb_agg(jsonb_build_object('charge_code',f.charge_code,'purpose',f.purpose,'amount_minor',f.amount_minor,'currency',f.currency,'paid_minor',nimena_v3_config.test_paid_total(c.id,c.revision,f.charge_code),'transactions',nimena_v3_config.test_fee_transactions(c.id,c.revision,f.charge_code),'verified',nimena_v3_config.test_paid_total(c.id,c.revision,f.charge_code)=f.amount_minor) order by f.charge_code),'[]'::jsonb)
from nimena_v3_config.intake_cases c cross join lateral nimena_v3_config.test_fee_options(c.id) f where c.id=p_case;
$$;
create or replace function nimena_v3_config.payment_test_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c nimena_v3_config.intake_cases%rowtype; a nimena_v3_config.payment_test_attempts%rowtype; t record; d jsonb; em text; code text; items jsonb; balance bigint;
begin
 if op not in ('payment_test_reserve','payment_test_status','detail') then return nimena_v3_config.institutional_dispatch(op,p);end if;
 d:=nimena_v3_config.institutional_dispatch('detail',jsonb_build_object('case_id',p->>'case_id'));
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if c.owner_id is distinct from u or c.grade not in ('student','graduate','associate','corporate','fellow','honorary') or c.state<>'test_ready' or d->>'correction_active'='true' then
 if op='detail' then return d;end if;raise exception 'Current owned standard application required';end if;
 if op='detail' then
 select coalesce(jsonb_agg(jsonb_build_object('charge_code',f.charge_code,'purpose',f.purpose,'payable',f.payable,'amount_minor',f.amount_minor,'currency',f.currency,'state',case when f.amount_minor=nimena_v3_config.test_paid_total(c.id,c.revision,f.charge_code) then 'verified' when z.state in ('initializing','ready','init_unknown') and z.payer_id is distinct from u then 'guest_pending' when z.state='verified' then 'partial_paid' else coalesce(z.state,'not_started') end,'reference',case when z.payer_id=u then z.reference else null end,'paid_minor',nimena_v3_config.test_paid_total(c.id,c.revision,f.charge_code),'transactions',nimena_v3_config.test_fee_transactions(c.id,c.revision,f.charge_code)) order by f.charge_code),'[]') into items
 from nimena_v3_config.test_fee_options(c.id) f left join lateral
 (select x.state,x.reference,x.payer_id from nimena_v3_config.payment_test_attempts x where x.case_id=c.id and x.case_revision=c.revision and x.charge_code=f.charge_code order by (x.state in ('initializing','ready','init_unknown')) desc,x.created_at desc,x.reference desc limit 1) z on true;
 return d||jsonb_build_object('payment_items',items,'payment_test',items->0);
 end if;
 code:=coalesce(nullif(p->>'charge_code',''),case c.grade when 'student' then 'A004' when 'graduate' then 'A003' when 'associate' then 'A005' when 'corporate' then 'A002' when 'fellow' then 'A013' when 'honorary' then 'A015' end);
 select * into t from nimena_v3_config.test_fee_options(c.id) f where f.charge_code=code;
 if not found then if op='detail' then return d;end if;raise exception 'Tariff unavailable';end if;
 select * into a from nimena_v3_config.payment_test_attempts where case_id=c.id and case_revision=c.revision and charge_code=t.charge_code order by created_at desc,reference desc limit 1;
 if (p->>'revision')::int is distinct from c.revision then raise exception 'Stale application';end if;
 if op='payment_test_status' then
 select * into a from nimena_v3_config.payment_test_attempts x where x.reference=p->>'reference' and x.case_id=c.id and x.case_revision=c.revision and x.charge_code=code and x.payer_id=u;
 if not found then raise exception 'Payment unavailable';end if;return to_jsonb(a);end if;
 if not exists(select 1 from nimena_v3_config.test_fee_options(c.id) f where f.charge_code=code and f.payable) then raise exception 'Charge not currently payable';end if;
 select * into a from nimena_v3_config.payment_test_attempts x where x.case_id=c.id and x.case_revision=c.revision and x.charge_code=code and x.state in ('initializing','ready','init_unknown');
 if found then if a.payer_id is distinct from u then raise exception 'Benefactor checkout pending; reconcile it first';end if;return to_jsonb(a)||jsonb_build_object('fresh',false);end if;
 balance:=t.amount_minor-nimena_v3_config.test_paid_total(c.id,c.revision,code);
 if balance<=0 then raise exception 'No unpaid balance';end if;
 select lower(email) into em from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false);
 if em is null then raise exception 'Verified payer required';end if;
 if c.grade='honorary' and (auth.jwt()->>'aal' is distinct from 'aal2' or not exists(select 1 from nimena_v3_config.actors x where x.user_id=u and x.role='nominator' and x.enabled)) then raise exception 'Authorised nominated test payer required';end if;
 insert into nimena_v3_config.payment_test_attempts(reference,case_id,case_revision,charge_code,payer_id,payer_email,amount_minor,currency)
 values('NIMV3TEST-'||replace(gen_random_uuid()::text,'-',''),c.id,c.revision,t.charge_code,u,em,balance,t.currency) returning * into a;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'payment_test_reserved',c.id);
 return to_jsonb(a)||jsonb_build_object('fresh',true);
end$$;


create or replace function nimena_v3_config.lifecycle_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r jsonb;
begin
 if op not in ('notice_list','notice_read','sandbox_receipt') then return nimena_v3_config.admin_dispatch(op,p);end if;
 if not exists(select 1 from nimena_v3_config.actors a join auth.users x on x.id=a.user_id where a.user_id=u and a.enabled and x.email_confirmed_at is not null and not coalesce(x.is_anonymous,false) and (x.banned_until is null or x.banned_until<now()) and (a.role in ('applicant','nominator','benefactor') or auth.jwt()->>'aal'='aal2')) then raise exception 'Verified session required';end if;
 if op='notice_list' then
 return coalesce((select jsonb_agg(to_jsonb(n) order by n.created_at desc,n.id) from (select id,case_id,case_revision,kind,created_at,read_at,email_state from nimena_v3_config.lifecycle_notices where recipient_id=u order by created_at desc,id limit 100) n),'[]');
 elsif op='notice_read' then
 update nimena_v3_config.lifecycle_notices set read_at=coalesce(read_at,now()) where id=(p->>'id')::uuid and recipient_id=u;
 return jsonb_build_object('ok',found);
 end if;
 select jsonb_build_object('reference',a.reference,'receipt','TEST-REC-'||substr(a.reference,11),'amount_kobo',a.amount_minor,'currency',a.currency,'grade',c.grade,'description',t.purpose,'case_reference',c.id,'paid_at',a.paid_at,'applicant_name',coalesce(case when c.grade='honorary' then s.content->'payload'->>'nominee' else s.content->'payload'->>'name' end,'Not recorded'))
 into r from nimena_v3_config.payment_test_attempts a
 join nimena_v3_config.intake_cases c on c.id=a.case_id
 join nimena_v3_config.intake_snapshots s on s.case_id=a.case_id and s.revision=a.case_revision
 join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code=a.charge_code
 where a.reference=p->>'reference' and c.owner_id=u and a.state='verified' and a.paid_at is not null and a.provider_id is not null and a.currency='NGN' and a.amount_minor>0;
 return r;
end$$;



create or replace function nimena_v3_config.payment_test_record(p_reference text,p_provider_id text,p_amount bigint,p_currency text,p_domain text,p_status text,p_email text,p_paid_at timestamptz)
returns boolean language plpgsql security definer set search_path='' as $$
declare a nimena_v3_config.payment_test_attempts%rowtype; c nimena_v3_config.intake_cases%rowtype;
begin
 if p_domain is distinct from 'test' or p_status is null or p_status not in ('success','reversed','failed','abandoned') or p_provider_id is null or p_provider_id!~'^[0-9]+$' then return false;end if;
 select * into a from nimena_v3_config.payment_test_attempts where reference=p_reference;if not found then return false;end if;
 select * into c from nimena_v3_config.intake_cases where id=a.case_id for update;
 select * into a from nimena_v3_config.payment_test_attempts where reference=p_reference for update;
 if p_amount is distinct from a.amount_minor or p_currency is distinct from a.currency or lower(p_email) is distinct from a.payer_email or (a.provider_id is not null and a.provider_id<>p_provider_id) then return false;end if;
 if p_status='success' and (p_paid_at is null or a.state in ('failed','abandoned','reversed')) then return false;end if;
 if a.state='verified' and p_status not in ('success','reversed') then return false;end if;
 update nimena_v3_config.payment_test_attempts set provider_id=p_provider_id,state=case when p_status='success' then 'verified' else p_status end,paid_at=coalesce(paid_at,p_paid_at),updated_at=now() where reference=p_reference;
 -- Test payment is retained independently from the live initial-payment clearance table.
 if a.payer_id is not null then
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(a.payer_id,'payment_test_'||p_status,a.case_id);
 else
 insert into nimena_v3_config.guest_payment_events(request_id,reference,event) values(a.guest_request_id,a.reference,p_status);
 end if;
 return true;
end$$;

-- Prevent silent reallocation of a settled or unresolved payment by revocation.
create function nimena_v3_config.guard_paid_benefactor() returns trigger language plpgsql set search_path='' as $$
begin
 if new.state is distinct from old.state and new.state='revoked' and exists(select 1 from nimena_v3_config.payment_test_attempts x where x.guest_request_id=old.id and x.state in ('initializing','ready','init_unknown','verified')) then raise exception 'Financial reconciliation required before revoking paid or unresolved support';end if;
 return new;
end$$;
create trigger v3_guard_paid_benefactor before update of state on nimena_v3_config.benefactor_requests for each row execute function nimena_v3_config.guard_paid_benefactor();
-- Service-only RPC: a confirmed invitation is not a checkout credential. Fresh email OTP is mandatory.
create function nimena_v3_config.guest_payment(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare rid uuid; cid uuid; b nimena_v3_config.benefactor_requests%rowtype;c nimena_v3_config.intake_cases%rowtype;
 g nimena_v3_config.guest_payment_access%rowtype;a nimena_v3_config.payment_test_attempts%rowtype; f record;code text;paid bigint;pledged_paid bigint;balance bigint;limit_left bigint;
begin
 if op in ('otp','authenticate') then
  if coalesce(p->>'token_hash','')!~'^[0-9a-f]{64}$' then return null;end if;
  select e.request_id into rid from nimena_v3_config.external_benefactor_invites e where e.token_hash=p->>'token_hash' and e.consumed_at is not null and e.decision in ('full','partial');
 else
  if coalesce(p->>'session_hash','')!~'^[0-9a-f]{64}$' then return null;end if;
  select x.request_id into rid from nimena_v3_config.guest_payment_access x where x.session_hash=p->>'session_hash' and x.session_until>now();
 end if;
 select q.case_id into cid from nimena_v3_config.benefactor_requests q where q.id=rid;
 if not found then return null;end if;
 select * into c from nimena_v3_config.intake_cases where id=cid for update;
 select * into b from nimena_v3_config.benefactor_requests where id=rid for update;
 if b.response_method is distinct from 'email_code' or b.state<>'confirmed' or b.accepted_kobo is null or b.accepted_kobo<=0 or b.case_revision<>c.revision or c.state<>'test_ready' or c.grade='honorary' or b.expires_at<=now() or not coalesce((p->'allow')?b.payer_email,false) then return null;end if;
 if exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing')) then return null;end if;
 insert into nimena_v3_config.guest_payment_access(request_id) values(rid) on conflict do nothing;
 select * into g from nimena_v3_config.guest_payment_access where request_id=rid for update;
 if op='otp' then
  if g.sends>=5 or g.otp_sent>now()-interval '60 seconds' or coalesce(p->>'otp_hash','')!~'^[0-9a-f]{64}$' then return jsonb_build_object('state','rate_limited');end if;
  update nimena_v3_config.guest_payment_access set otp_hash=p->>'otp_hash',otp_until=least(b.expires_at,now()+interval '10 minutes'),otp_sent=now(),sends=sends+1,attempts=0 where request_id=rid;
  return jsonb_build_object('state','ok','email',b.payer_email,'request_id',rid,'send_number',g.sends+1);
 elsif op='authenticate' then
  if g.otp_hash is null or g.otp_until<=now() or g.attempts>=5 or coalesce(p->>'new_session_hash','')!~'^[0-9a-f]{64}$' then return jsonb_build_object('state','code_expired');end if;
  if g.otp_hash is distinct from p->>'otp_hash' then update nimena_v3_config.guest_payment_access set attempts=attempts+1 where request_id=rid;return jsonb_build_object('state','wrong_code');end if;
  update nimena_v3_config.guest_payment_access set otp_hash=null,otp_until=null,session_hash=p->>'new_session_hash',session_until=least(b.expires_at,now()+interval '30 minutes') where request_id=rid;
  return jsonb_build_object('state','ok');
 end if;
 if g.session_hash is distinct from p->>'session_hash' or g.session_until<=now() then return null;end if;
 code:=(nimena_v3_config.classified_test_codes(c.id))[case b.purpose when 'application' then 1 when 'admission' then 2 else 3 end];
 if op='verify' or op='receipt' then
  select * into a from nimena_v3_config.payment_test_attempts x where x.reference=p->>'reference' and x.guest_request_id=rid and x.case_id=c.id and x.case_revision=c.revision;
  if not found then return null;end if;
  if op='receipt' then
   if a.state<>'verified' or a.paid_at is null or a.provider_id is null then return null;end if;
   return jsonb_build_object('reference',a.reference,'receipt','TEST-REC-'||substr(a.reference,11),'amount_kobo',a.amount_minor,'currency',a.currency,'grade',c.grade,'description','Benefactor contribution: '||b.purpose,'case_reference',c.id,'paid_at',a.paid_at,'applicant_name',coalesce(c.payload->>'name','Not recorded'));
  end if;return to_jsonb(a);
 end if;
 select * into f from nimena_v3_config.test_fee_options(c.id) z where z.charge_code=code;
 if not found then return jsonb_build_object('state','not_payable','purpose',b.purpose);end if;
 paid:=nimena_v3_config.test_paid_total(c.id,c.revision,code);balance:=greatest(0,f.amount_minor-paid);
 select coalesce(sum(x.amount_minor),0)::bigint into pledged_paid from nimena_v3_config.payment_test_attempts x where x.guest_request_id=rid and x.state='verified' and x.provider_id is not null and x.paid_at is not null;
 limit_left:=greatest(0,least(balance,b.accepted_kobo-pledged_paid));
 select * into a from nimena_v3_config.payment_test_attempts x where x.case_id=c.id and x.case_revision=c.revision and x.charge_code=code and x.state in ('initializing','ready','init_unknown');
 if op='status' then return jsonb_build_object('state','ok','purpose',b.purpose,'amount_minor',f.amount_minor,'paid_minor',paid,'remaining_minor',limit_left,'payable',f.payable and limit_left>0 and (a.reference is null or a.guest_request_id=rid),'reference',case when a.guest_request_id=rid then a.reference else null end,'checkout_pending',a.reference is not null,'transactions',(select coalesce(jsonb_agg(jsonb_build_object('reference',x.reference,'amount_minor',x.amount_minor,'state',x.state) order by x.created_at desc),'[]') from nimena_v3_config.payment_test_attempts x where x.guest_request_id=rid));end if;
 if op<>'reserve' or not f.payable or limit_left<=0 then return null;end if;
 if a.reference is not null then if a.guest_request_id is distinct from rid then return null;end if;return to_jsonb(a)||jsonb_build_object('fresh',false);end if;
 insert into nimena_v3_config.payment_test_attempts(reference,case_id,case_revision,charge_code,guest_request_id,payer_email,amount_minor,currency)
 values('NIMV3TEST-'||replace(gen_random_uuid()::text,'-',''),c.id,c.revision,code,rid,b.payer_email,limit_left,'NGN') returning * into a;
 insert into nimena_v3_config.guest_payment_events(request_id,reference,event) values(rid,a.reference,'reserved');
 return to_jsonb(a)||jsonb_build_object('fresh',true);
end$$;
create function public.v3_guest_payment(op text,p jsonb) returns jsonb language sql security invoker set search_path='' as $$select nimena_v3_config.guest_payment(op,p)$$;
revoke all on function nimena_v3_config.guest_payment(text,jsonb),public.v3_guest_payment(text,jsonb),nimena_v3_config.test_paid_total(uuid,int,text),nimena_v3_config.test_fee_transactions(uuid,int,text),nimena_v3_config.guard_paid_benefactor() from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.guest_payment(text,jsonb),public.v3_guest_payment(text,jsonb) to service_role;
commit;
