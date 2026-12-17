-- Staged 029: account-free Council-designated Honorary payer. No new fee or payer decision.
begin;
create function nimena_v3_config.honorary_guest_binding(p_request uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.benefactor_requests b join nimena_v3_config.intake_cases c on c.id=b.case_id and c.revision=b.case_revision
 join nimena_v3_config.final_lists l on l.case_id=c.id and l.case_revision=c.revision join auth.users u on u.id=c.owner_id
 where b.id=p_request and c.grade='honorary' and c.state='test_ready' and b.purpose='admission' and nimena_v3_config.institutional_stage(c.id,c.revision) in ('conditions','active_test')
 and nimena_v3_config.test_final_list_clear(c.id) and l.content->'cases'->0->'conferral'->>'charge_code'='A015'
 and l.content->'cases'->0->'conferral'->>'payer_email'=b.payer_email
 and (l.content->'cases'->0->'conferral'->>'amount_minor')::bigint=b.limit_kobo
 and not (l.content->'cases'->0->'conferral'->>'payer_basis'='nominator' and b.payer_email=lower(u.email)));
$$;
create function nimena_v3_config.queue_honorary_guest_payer() returns trigger language plpgsql set search_path='' as $$
declare c nimena_v3_config.intake_cases%rowtype;f jsonb;email text;minor bigint;owner_email text;
begin
 if new.action<>'approve_list' or new.to_stage<>'conditions' then return new;end if;
 select * into c from nimena_v3_config.intake_cases where id=new.case_id and revision=new.case_revision;
 if not found or c.grade<>'honorary' then return new;end if;
 select l.content->'cases'->0->'conferral' into f from nimena_v3_config.final_lists l where l.case_id=c.id and l.case_revision=c.revision and l.id::text=new.record->>'list_id';
 if f is null or f->>'charge_code' is distinct from 'A015' then return new;end if;
 email:=lower(f->>'payer_email');minor:=(f->>'amount_minor')::bigint;
 select lower(u.email) into owner_email from auth.users u where u.id=c.owner_id;
 if f->>'payer_basis'='nominator' and email=owner_email then return new;end if;
 -- Existing voluntary invitation cap remains in force; larger case amounts stay held for a separately approved channel.
 if minor not between 1 and 10000000000 or email!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then return new;end if;
 insert into nimena_v3_config.benefactor_requests(case_id,case_revision,payer_email,purpose,limit_kobo,expires_at)
 values(c.id,c.revision,email,'admission',minor,now()+interval '7 days') on conflict do nothing;
 return new;
end$$;
revoke all on function nimena_v3_config.honorary_guest_binding(uuid),nimena_v3_config.queue_honorary_guest_payer() from public,anon,authenticated,service_role;
create trigger v3_queue_honorary_payer after insert on nimena_v3_config.institutional_events for each row execute function nimena_v3_config.queue_honorary_guest_payer();
create or replace function nimena_v3_config.honorary_fee_option(p_case uuid) returns table(charge_code text,purpose text,amount_minor bigint,currency text,payable boolean)
language sql stable set search_path='' as $$
select t.charge_code,t.purpose,(l.content->'cases'->0->'conferral'->>'amount_minor')::bigint,t.currency,
 nimena_v3_config.test_final_list_clear(c.id)
 from nimena_v3_config.intake_cases c join nimena_v3_config.final_lists l on l.case_id=c.id and l.case_revision=c.revision
 join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code='A015' and t.basis='honorary' and t.amount_kind='minimum'
 join auth.users u on u.id=c.owner_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 where c.id=p_case and c.grade='honorary' and c.state='test_ready' and nimena_v3_config.institutional_stage(c.id,c.revision) in ('conditions','active_test')
 and l.content->'cases'->0->'conferral'->>'charge_code'='A015' and l.content->'cases'->0->'conferral'->>'currency'='NGN'
 and l.content->'cases'->0->'conferral'->>'payer_basis' in ('nominee','nominator','sponsor','organisation','endowment')
 and coalesce(l.content->'cases'->0->'conferral'->>'payer_email','')~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
 and (l.content->'cases'->0->'conferral'->>'amount_minor')::bigint>=t.amount_minor
 and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing'));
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
 select coalesce(jsonb_agg(jsonb_build_object('charge_code',f.charge_code,'purpose',f.purpose,'payable',f.payable and (c.grade<>'honorary' or exists(select 1 from nimena_v3_config.final_lists l join auth.users au on au.id=c.owner_id where l.case_id=c.id and l.case_revision=c.revision and l.content->'cases'->0->'conferral'->>'payer_basis'='nominator' and l.content->'cases'->0->'conferral'->>'payer_email'=lower(au.email))),'amount_minor',f.amount_minor,'currency',f.currency,'state',case when f.amount_minor=nimena_v3_config.test_paid_total(c.id,c.revision,f.charge_code) then 'verified' when z.state in ('initializing','ready','init_unknown') and z.payer_id is distinct from u then 'guest_pending' when z.state='verified' then 'partial_paid' else coalesce(z.state,'not_started') end,'reference',case when z.payer_id=u then z.reference else null end,'paid_minor',nimena_v3_config.test_paid_total(c.id,c.revision,f.charge_code),'transactions',nimena_v3_config.test_fee_transactions(c.id,c.revision,f.charge_code)) order by f.charge_code),'[]') into items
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
 if c.grade='honorary' and (auth.jwt()->>'aal' is distinct from 'aal2' or not exists(select 1 from nimena_v3_config.actors x where x.user_id=u and x.role='nominator' and x.enabled) or not exists(select 1 from nimena_v3_config.final_lists l where l.case_id=c.id and l.case_revision=c.revision and l.content->'cases'->0->'conferral'->>'payer_basis'='nominator' and l.content->'cases'->0->'conferral'->>'payer_email'=em)) then raise exception 'Authorised nominated test payer required';end if;
 insert into nimena_v3_config.payment_test_attempts(reference,case_id,case_revision,charge_code,payer_id,payer_email,amount_minor,currency)
 values('NIMV3TEST-'||replace(gen_random_uuid()::text,'-',''),c.id,c.revision,t.charge_code,u,em,balance,t.currency) returning * into a;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'payment_test_reserved',c.id);
 return to_jsonb(a)||jsonb_build_object('fresh',true);
end$$;



create or replace function nimena_v3_config.guest_payment(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
 if b.response_method is distinct from 'email_code' or b.state<>'confirmed' or b.accepted_kobo is null or b.accepted_kobo<=0 or b.case_revision<>c.revision or c.state<>'test_ready' or (c.grade='honorary' and not nimena_v3_config.honorary_guest_binding(b.id)) or b.expires_at<=now() or not coalesce((p->'allow')?b.payer_email,false) then return null;end if;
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
 code:=case when c.grade='honorary' then 'A015' else (nimena_v3_config.classified_test_codes(c.id))[case b.purpose when 'application' then 1 when 'admission' then 2 else 3 end] end;
 if op='verify' or op='receipt' then
  select * into a from nimena_v3_config.payment_test_attempts x where x.reference=p->>'reference' and x.guest_request_id=rid and x.case_id=c.id and x.case_revision=c.revision;
  if not found then return null;end if;
  if op='receipt' then
   if a.state<>'verified' or a.paid_at is null or a.provider_id is null then return null;end if;
   return jsonb_build_object('reference',a.reference,'receipt','TEST-REC-'||substr(a.reference,11),'amount_kobo',a.amount_minor,'currency',a.currency,'grade',c.grade,'description',case when c.grade='honorary' then 'Honorary conferral — Council-designated payer' else 'Benefactor contribution: '||b.purpose end,'case_reference',c.id,'paid_at',a.paid_at,'applicant_name',coalesce(case when c.grade='honorary' then c.payload->>'nominee' else c.payload->>'name' end,'Not recorded'));
  end if;return to_jsonb(a);
 end if;
 select * into f from nimena_v3_config.test_fee_options(c.id) z where z.charge_code=code;
 if not found then return jsonb_build_object('state','not_payable','purpose',case when c.grade='honorary' then 'Honorary conferral' else b.purpose end);end if;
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

CREATE OR REPLACE FUNCTION nimena_v3_config.guest_benefactor(op text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r nimena_v3_config.benefactor_requests%rowtype; c nimena_v3_config.intake_cases%rowtype; e nimena_v3_config.external_benefactor_invites%rowtype; rid uuid; cid uuid; decision text; amount bigint; applicant_email text; hash text; ok jsonb:=jsonb_build_object('state','ok');
begin
 if op='issue' or op='notice' then
  rid:=(p->>'id')::uuid;
 else
  hash:=p->>'token_hash';
  if hash is null or hash !~ '^[0-9a-f]{64}$' then return jsonb_build_object('state','invalid');end if;
  select request_id into rid from nimena_v3_config.external_benefactor_invites where token_hash=hash;
 end if;
 select case_id into cid from nimena_v3_config.benefactor_requests where id=rid;
 if not found then return jsonb_build_object('state','invalid');end if;
 select * into c from nimena_v3_config.intake_cases where id=cid for update;
 select * into r from nimena_v3_config.benefactor_requests where id=rid for update;
 if op='notice' then
  if r.response_method='email_code' and r.applicant_notice_state='pending' then
   update nimena_v3_config.benefactor_requests set applicant_notice_state=case when p->>'accepted'='yes' then 'provider_accepted' else 'delivery_unknown' end where id=rid;
   return ok;
  end if;
  return jsonb_build_object('state','invalid');
 end if;
 if r.state<>'pending' or r.expires_at<=now() or r.case_revision<>c.revision or c.state<>'test_ready' or (c.grade='honorary' and not nimena_v3_config.honorary_guest_binding(r.id)) then return jsonb_build_object('state','invalid');end if;
 if op='issue' then
  if c.owner_id is distinct from (p->>'owner_id')::uuid or not exists(select 1 from nimena_v3_config.actors a where a.user_id=c.owner_id and (a.role='applicant' or (a.role='nominator' and c.grade='honorary' and nimena_v3_config.honorary_guest_binding(r.id))) and a.enabled) or not coalesce((p->'allow') ? r.payer_email,false) then return jsonb_build_object('state','invalid');end if;
  hash:=p->>'token_hash';
  if hash is null or hash !~ '^[0-9a-f]{64}$' then return jsonb_build_object('state','invalid');end if;
  if exists(select 1 from nimena_v3_config.external_benefactor_invites where request_id=rid) then return jsonb_build_object('state','not_queued');end if;
  if (select count(*) from nimena_v3_config.external_benefactor_invites x join nimena_v3_config.benefactor_requests b on b.id=x.request_id where b.case_id=cid and x.issued_at>now()-interval '1 day')>=3 then return jsonb_build_object('state','rate_limited');end if;
  update nimena_v3_config.invitation_delivery set state='sending',provider_id=null,updated_at=now() where request_id=rid and state in ('queued','provider_accepted');
  if not found then return jsonb_build_object('state','not_queued');end if;
  insert into nimena_v3_config.external_benefactor_invites(request_id,token_hash) values(rid,hash);
  update nimena_v3_config.benefactor_requests set external_invite_issued_at=now() where id=rid;
  return ok||jsonb_build_object('payer_email',r.payer_email,'purpose',r.purpose,'limit_kobo',r.limit_kobo,'grade',c.grade,'applicant',coalesce(nullif(case when c.grade='honorary' then c.payload->>'nominee' else c.payload->>'name' end,''),'NIMENA applicant'),'reference',c.id,'expires_at',r.expires_at);
 end if;
 select * into e from nimena_v3_config.external_benefactor_invites where request_id=rid and token_hash=hash for update;
 if not found or e.consumed_at is not null then return jsonb_build_object('state','invalid');end if;
 if op='view' then return ok||jsonb_build_object('purpose',r.purpose,'limit_kobo',r.limit_kobo,'grade',c.grade,'expires_at',r.expires_at,'applicant',coalesce(nullif(case when c.grade='honorary' then c.payload->>'nominee' else c.payload->>'name' end,''),'NIMENA applicant'),'reference',c.id);end if;
 if op='otp' then
  if e.otp_sends>=3 or (e.otp_sent_at is not null and e.otp_sent_at>now()-interval '60 seconds') then return jsonb_build_object('state','rate_limited');end if;
  if coalesce(p->>'otp_hash','') !~ '^[0-9a-f]{64}$' then return jsonb_build_object('state','invalid');end if;
  update nimena_v3_config.external_benefactor_invites set otp_hash=p->>'otp_hash',otp_expires_at=least(now()+interval '10 minutes',r.expires_at),otp_sent_at=now(),otp_sends=otp_sends+1,otp_attempts=0 where request_id=rid;
  return ok||jsonb_build_object('payer_email',r.payer_email,'request_id',rid,'send_number',e.otp_sends+1);
 end if;
 if op<>'respond' then return jsonb_build_object('state','invalid');end if;
 if e.otp_hash is null or e.otp_expires_at<=now() or e.otp_attempts>=5 then return jsonb_build_object('state','code_expired');end if;
 if e.otp_hash is distinct from p->>'otp_hash' then
  update nimena_v3_config.external_benefactor_invites set otp_attempts=otp_attempts+1 where request_id=rid;
  return jsonb_build_object('state','wrong_code');
 end if;
 decision:=p->>'decision';
 if c.grade='honorary' and decision='partial' then return jsonb_build_object('state','invalid_response');end if;
 if decision is null or decision not in ('full','partial','decline') or p->>'consent' is distinct from 'yes' or coalesce(p->>'relationship','') not in ('Parent / guardian','Relative','Friend','Mentor','Employer','Educational institution','Foundation','Professional organisation','Other') or length(coalesce(p->>'comments',''))>1000 then return jsonb_build_object('state','invalid_response');end if;
 if decision='full' then amount:=r.limit_kobo;elsif decision='decline' then amount:=0;else
  if coalesce(p->>'amount_kobo','') !~ '^[0-9]{1,11}$' then return jsonb_build_object('state','invalid_response');end if;
  amount:=(p->>'amount_kobo')::bigint;
  if amount<=0 or amount>=r.limit_kobo then return jsonb_build_object('state','invalid_response');end if;
 end if;
 update nimena_v3_config.benefactor_requests set state=case when decision='decline' then 'declined' else 'confirmed' end, accepted_kobo=amount,response_method='email_code',responded_at=now(),applicant_notice_state='pending' where id=rid;
 update nimena_v3_config.external_benefactor_invites set consumed_at=now(),otp_hash=null,otp_expires_at=null,relationship=p->>'relationship',comments=nullif(p->>'comments',''),decision=p->>'decision' where request_id=rid;
 select email into applicant_email from auth.users where id=c.owner_id and email_confirmed_at is not null;
 return ok||jsonb_build_object('decision',decision,'amount_kobo',amount,'request_id',rid,'applicant_email',applicant_email,'case_id',c.id,'purpose',r.purpose);
end $function$;
create or replace function nimena_v3_config.honorary_conferral_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();c nimena_v3_config.intake_cases%rowtype;l nimena_v3_config.final_lists%rowtype;f nimena_v3_config.test_finance_reconciliations%rowtype;
 r nimena_v3_config.test_honorary_register%rowtype;i nimena_v3_config.test_recognition_records%rowtype;last_record nimena_v3_config.institutional_events%rowtype;
 d jsonb;rec jsonb;packet jsonb;arrangement jsonb;stage text;office_name text;action_name text;eid uuid;eff date;verification jsonb;
begin
 if op not in ('detail','institutional_detail','institutional_action') then return nimena_v3_config.honorary_dispatch(op,p);end if;
 if op='institutional_action' and p->>'action' not in ('reconcile_honorary_test','record_honorary_recognition','register_honorary_test','restore_honorary_test') then return nimena_v3_config.honorary_dispatch(op,p);end if;
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if not found then raise exception 'Case unavailable';end if;
 if c.grade<>'honorary' then return nimena_v3_config.honorary_dispatch(op,p);end if;
 if op in ('detail','institutional_detail') then d:=nimena_v3_config.honorary_dispatch(op,p);end if;
 stage:=nimena_v3_config.institutional_stage(c.id,c.revision);office_name:=p->>'office';action_name:=p->>'action';
 if stage not in ('conditions','active_test') then if op='institutional_action' then raise exception 'Final-list approval required';end if;return d;end if;
 if op='detail' and c.owner_id<>u then return d;end if;
 select * into l from nimena_v3_config.final_lists where case_id=c.id and case_revision=c.revision;
 select * into f from nimena_v3_config.test_finance_reconciliations where case_id=c.id and case_revision=c.revision order by recorded_at desc,id desc limit 1;
 select * into i from nimena_v3_config.test_recognition_records where case_id=c.id and case_revision=c.revision;
 select * into r from nimena_v3_config.test_honorary_register where case_id=c.id and case_revision=c.revision;
 packet:=nimena_v3_config.test_payment_packet(c.id);arrangement:=l.content->'cases'->0->'conferral';
 if op in ('detail','institutional_detail') then
 return d||jsonb_build_object('honorary_conferral',jsonb_build_object('arrangement',arrangement,'guest_request',case when c.owner_id=u then (select jsonb_build_object('id',b.id,'state',b.state,'external_invite_issued_at',b.external_invite_issued_at,'expires_at',b.expires_at) from nimena_v3_config.benefactor_requests b where b.case_id=c.id and b.case_revision=c.revision and b.purpose='admission' order by b.created_at desc limit 1) else null end,'payments',packet,'finance_clear',nimena_v3_config.test_finance_current(c.id),'finance_id',f.id,
 'final_list_clear',nimena_v3_config.test_final_list_clear(c.id),'recognition_complete',i.id is not null,'registered',r.id is not null,
 'current',r.id is not null and r.finance_id=f.id and nimena_v3_config.test_finance_current(c.id),'effective_date',r.effective_date,'recognition_date',i.recognition_date));
 end if;
 if auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v3_config.institutional_can(c.id,u,office_name)
 or (p->>'revision')::int is distinct from c.revision or p->>'list_id' is distinct from l.id::text or p->>'conflict_free' is distinct from 'yes'
 or not nimena_v3_config.test_final_list_clear(c.id) then raise exception 'Independent current final-list packet required';end if;
 select * into last_record from nimena_v3_config.institutional_events where case_id=c.id and case_revision=c.revision order by seq desc limit 1;
 if p->>'last_event' is distinct from last_record.id::text then raise exception 'Stale institutional packet';end if;
 rec:=p->'record';
 if jsonb_typeof(rec) is distinct from 'object' or not rec @> '{"sandbox_only":true}'::jsonb or length(btrim(coalesce(rec->>'reason',''))) not between 3 and 2000 or length(btrim(coalesce(rec->>'authority_reference',''))) not between 3 and 2000 then raise exception 'Test authority and reasons required';end if;
 if action_name='reconcile_honorary_test' then
 if office_name<>'finance' or not rec @> '{"payments_checked":true}'::jsonb or jsonb_array_length(packet)<>1 or packet->0->>'verified' is distinct from 'true' then raise exception 'Exact provider-verified A015 transaction required';end if;
 if nimena_v3_config.test_finance_current(c.id) then return jsonb_build_object('id',f.id);end if;
 insert into nimena_v3_config.test_finance_reconciliations(case_id,case_revision,list_id,actor_id,payments,authority_reference,reason) values(c.id,c.revision,l.id,u,packet,rec->>'authority_reference',rec->>'reason') returning id into eid;
 else
 if office_name<>'secretariat' or f.actor_id is not distinct from u or p->>'finance_id' is distinct from f.id::text or not nimena_v3_config.test_finance_current(c.id) then raise exception 'Separate Finance verification required';end if;
 if action_name='record_honorary_recognition' then
 if stage<>'conditions' or i.id is not null or not rec @> '{"recognition_checked":true}'::jsonb or coalesce(rec->>'recognition_date','')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or length(btrim(coalesce(rec->>'recognition_evidence',''))) not between 3 and 2000 then raise exception 'Formal recognition record required';end if;
 eff:=(rec->>'recognition_date')::date;if eff>current_date or eff<f.recorded_at::date then raise exception 'Recognition must follow payment reconciliation';end if;
 insert into nimena_v3_config.test_recognition_records(case_id,case_revision,list_id,finance_id,actor_id,recognition_date,evidence_reference,authority_reference)
 values(c.id,c.revision,l.id,f.id,u,eff,rec->>'recognition_evidence',rec->>'authority_reference') returning id into eid;
 elsif action_name='register_honorary_test' then
 if stage<>'conditions' or r.id is not null or i.id is null or not rec @> '{"conditions_checked":true,"nonmember_checked":true}'::jsonb or coalesce(rec->>'effective_date','')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or length(btrim(coalesce(rec->>'conditions_evidence',''))) not between 3 and 2000 then raise exception 'Complete recognition and conditions required';end if;
 eff:=(rec->>'effective_date')::date;if eff>current_date or eff<i.recognition_date then raise exception 'Invalid effective date';end if;
 select v.record into verification from nimena_v3_config.nomination_verifications v where v.case_id=c.id and v.case_revision=c.revision;
 if not nimena_v3_config.honorary_nonmember_email(c.id) or length(btrim(coalesce(verification->>'identity_reference',''))) not between 3 and 2000 then raise exception 'Nominee verification required';end if;
 insert into nimena_v3_config.test_honorary_register(case_id,case_revision,nominee_name,nominee_email,identity_reference,list_id,finance_id,recognition_id,effective_date,registered_by)
 values(c.id,c.revision,c.payload->>'nominee',lower(btrim(c.payload->>'nominee_email')),verification->>'identity_reference',l.id,f.id,i.id,eff,u) returning id into eid;
 insert into nimena_v3_config.institutional_events(case_id,case_revision,seq,actor_id,office,action,from_stage,to_stage,record) values(c.id,c.revision,last_record.seq+1,u,office_name,action_name,stage,'active_test',rec||jsonb_build_object('honorary_register_id',eid,'test_only',true));
 elsif action_name='restore_honorary_test' then
 if stage<>'active_test' or r.id is null or i.id is null or r.finance_id=f.id or not rec @> '{"conditions_checked":true,"recovery_checked":true}'::jsonb or length(btrim(coalesce(rec->>'conditions_evidence',''))) not between 3 and 2000 then raise exception 'Current test recognition recovery required';end if;
 update nimena_v3_config.test_honorary_register set finance_id=f.id where id=r.id;
 insert into nimena_v3_config.institutional_events(case_id,case_revision,seq,actor_id,office,action,from_stage,to_stage,record) values(c.id,c.revision,last_record.seq+1,u,office_name,action_name,stage,'active_test',rec||jsonb_build_object('honorary_register_id',r.id,'previous_finance_id',r.finance_id,'finance_id',f.id,'test_only',true)) returning id into eid;
 else raise exception 'Unknown conferral action';end if;end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,action_name,eid);return jsonb_build_object('id',eid);
end$$;

commit;
