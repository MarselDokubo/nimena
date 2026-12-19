-- Run only on an isolated test database with migrations 007–029 applied and one enabled test applicant.
-- Fictional payment/provider fixtures; never call Paystack from SQL. All fixture rows rolled back.
begin;


do $test$ declare absent uuid:='00000000-0000-0000-0000-000000000000'; x text;begin
 if nimena_v3_config.test_paid_total(absent,1,'A003')<>0 then raise exception 'empty paid total';end if;
 if nimena_v3_config.test_fee_transactions(absent,1,'A003')<>'[]'::jsonb then raise exception 'empty fee transactions';end if;
 if nimena_v3_config.payment_test_clear(absent) then raise exception 'missing case cleared';end if;
 if nimena_v3_config.test_payment_packet(absent)<>'[]'::jsonb then raise exception 'missing case packet';end if;
 if nimena_v3_config.test_certificate_current(absent) then raise exception 'missing certificate cleared';end if;
 if nimena_v3_config.honorary_guest_binding(absent) then raise exception 'unknown payer bound';end if;
 if nimena_v3_config.guest_payment('status','{"session_hash":"invalid"}'::jsonb) is not null then raise exception 'invalid guest session accepted';end if;
 foreach x in array array['anon','authenticated'] loop
 if has_function_privilege(x,'public.v3_guest_payment(text,jsonb)','execute') or has_function_privilege(x,'public.v3_certificate_artifact_finish(jsonb)','execute') then raise exception 'untrusted service RPC granted';end if;
 end loop;
end $test$;

do $fixture$
declare owner uuid;cid uuid:=gen_random_uuid();bid uuid:=gen_random_uuid();f record;c nimena_v3_config.intake_cases%rowtype;r jsonb;ref text;
 token text:=repeat('a',64);otp text:=repeat('b',64);sess text:=repeat('c',64);email text:='fixture-payer@example.invalid';a text:='NIMV3TEST-'||repeat('d',32);g text:='NIMV3TEST-'||repeat('e',32);allow jsonb:='["fixture-payer@example.invalid"]';params jsonb;
begin
 select user_id into owner from nimena_v3_config.actors where role='applicant' and enabled limit 1;
 if owner is null then raise exception 'No existing authorized test identity for scratch fixture';end if;
 select p.rule_version,p.form_code,p.form_version into f from nimena_v3_config.form_profiles p where p.grade='graduate' and p.rule_version='AGM-2026-12-12-v1';
 insert into nimena_v3_config.intake_cases(id,owner_id,rule_version,grade,route_code,form_code,form_version,payload,state) values(cid,owner,f.rule_version,'graduate','GM1',f.form_code,f.form_version,'{"name":"Fictional test applicant"}','test_ready') returning * into c;
 insert into nimena_v3_config.intake_snapshots(case_id,revision,content) values(cid,1,to_jsonb(c));
 insert into nimena_v3_config.benefactor_requests(id,case_id,case_revision,payer_email,purpose,limit_kobo,accepted_kobo,response_method,state,expires_at) values(bid,cid,1,email,'application',450000,450000,'email_code','confirmed',now()+interval '1 day');
 insert into nimena_v3_config.external_benefactor_invites(request_id,token_hash,consumed_at,decision) values(bid,token,now(),'full');
 if nimena_v3_config.payment_test_clear(cid) then raise exception 'Unpaid claim cleared';end if;
 r:=nimena_v3_config.guest_payment('otp',jsonb_build_object('token_hash',token,'otp_hash',otp,'allow',allow));
 if r->>'state' is distinct from 'ok' then raise exception 'OTP issue failed: %',r;end if;
 r:=nimena_v3_config.guest_payment('authenticate',jsonb_build_object('token_hash',token,'otp_hash',repeat('f',64),'new_session_hash',sess,'allow',allow));
 if r->>'state' is distinct from 'wrong_code' then raise exception 'Incorrect code accepted';end if;
 r:=nimena_v3_config.guest_payment('authenticate',jsonb_build_object('token_hash',token,'otp_hash',otp,'new_session_hash',sess,'allow',allow));
 if r->>'state' is distinct from 'ok' then raise exception 'Correct code rejected';end if;
 params:=jsonb_build_object('session_hash',sess,'allow',allow);
 r:=nimena_v3_config.guest_payment('reserve',params);
 if r->>'fresh' is distinct from 'true' or (r->>'amount_minor')::bigint is distinct from 450000::bigint then raise exception 'Wrong guest reservation: %',r;end if;
 ref:=r->>'reference';
 r:=nimena_v3_config.guest_payment('reserve',params);
 if r->>'fresh' is distinct from 'false' or r->>'reference' is distinct from ref then raise exception 'Duplicate reservation not reused';end if;
 begin
  insert into nimena_v3_config.payment_test_attempts(reference,case_id,case_revision,charge_code,payer_id,payer_email,amount_minor,currency) values(a,cid,1,'A003',owner,'fixture-applicant@example.invalid',300000,'NGN');
  raise exception 'Concurrent checkout accepted';
 exception when unique_violation then null;end;
 if nimena_v3_config.payment_test_record(ref,'990001',450001,'NGN','test','success',email,now()) then raise exception 'Wrong amount accepted';end if;
 if nimena_v3_config.payment_test_record(ref,'990001',450000,'NGN','live','success',email,now()) then raise exception 'Live domain accepted';end if;
 if not nimena_v3_config.payment_test_record(ref,'990001',450000,'NGN','test','success',email,now()) then raise exception 'Guest settlement rejected';end if;
 if not nimena_v3_config.payment_test_record(ref,'990001',450000,'NGN','test','success',email,now()) then raise exception 'Duplicate success not idempotent';end if;
 if (select count(*) from nimena_v3_config.guest_payment_events where reference=ref and event='success')<>1 then raise exception 'Duplicate payment audit event';end if;
 if nimena_v3_config.test_paid_total(cid,1,'A003')<>450000 or nimena_v3_config.payment_test_clear(cid) then raise exception 'Partial support cleared full fee';end if;
 r:=nimena_v3_config.guest_payment('receipt',params||jsonb_build_object('reference',ref));
 if (r->>'amount_kobo')::bigint is distinct from 450000::bigint then raise exception 'Guest receipt wrong';end if;
 begin
  update nimena_v3_config.benefactor_requests set state='revoked' where id=bid;
  raise exception 'Paid benefactor revoked';
 exception when raise_exception then if sqlerrm='Paid benefactor revoked' then raise;end if;end;
 insert into nimena_v3_config.payment_test_attempts(reference,case_id,case_revision,charge_code,payer_id,payer_email,amount_minor,currency,state) values(a,cid,1,'A003',owner,'fixture-applicant@example.invalid',300000,'NGN','ready');
 if not nimena_v3_config.payment_test_record(a,'990002',300000,'NGN','test','success','fixture-applicant@example.invalid',now()) then raise exception 'Applicant remainder rejected';end if;
 if nimena_v3_config.test_paid_total(cid,1,'A003')<>750000 or not nimena_v3_config.payment_test_clear(cid) then raise exception 'Exact settlement failed';end if;
 r:=nimena_v3_config.test_payment_packet(cid);
 if r->0->>'verified' is distinct from 'true' or jsonb_array_length(r->0->'transactions')<>2 then raise exception 'Finance packet failed: %',r;end if;
 if not nimena_v3_config.payment_test_record(ref,'990001',450000,'NGN','test','reversed',email,now()) then raise exception 'Reversal rejected';end if;
 if nimena_v3_config.test_paid_total(cid,1,'A003')<>300000 or nimena_v3_config.payment_test_clear(cid) then raise exception 'Reversal did not hold fee';end if;
 if nimena_v3_config.guest_payment('receipt',params||jsonb_build_object('reference',ref)) is not null then raise exception 'Reversed receipt available';end if;
 r:=nimena_v3_config.guest_payment('reserve',params);
 if r->>'fresh' is distinct from 'true' or (r->>'amount_minor')::bigint is distinct from 450000::bigint or r->>'reference'=ref then raise exception 'Recovery checkout failed: %',r;end if;
end $fixture$;
select 'PASS: guest payment and security smoke checks' as result;
rollback;
