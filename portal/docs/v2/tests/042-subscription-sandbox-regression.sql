
-- Rollback-only integration regression. Synthetic records and mocked provider responses.
do $test$
declare u uuid:=gen_random_uuid(); stranger uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); ref text; p jsonb; amount bigint; mail text; receipt text; denied boolean; ok boolean; checks integer:=0; d date:=(now() at time zone 'Africa/Lagos')::date;
begin
 begin
 mail:='nimena-sub-test-'||u::text||'@example.invalid';
 insert into auth.users(id,email,email_confirmed_at,aud,role,created_at,updated_at) values(u,mail,now(),'authenticated','authenticated',now(),now()),(stranger,'nimena-sub-test-'||stranger::text||'@example.invalid',now(),'authenticated','authenticated',now(),now());
 insert into nimena_v2.test_access(user_id,enabled) values(u,true),(stranger,true) on conflict(user_id) do update set enabled=true;
 insert into nimena_v2.cases(id,applicant_id,initiator_id,grade,route,intake,stage,test_only) values(c,u,u,'graduate','GM1','application','active',true);
 insert into nimena_v2.register(user_id,membership_number,grade,case_id,effective_date,approved_at) values(u,'TEST-V2-SUB-'||u::text,'graduate',c,d-400,now());
 perform set_config('request.jwt.claim.sub',u::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'aal','aal1')::text,true);
 denied:=false;begin perform nimena_v2.subscription_test_reserve();exception when others then if sqlerrm='MFA required' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'MFA bypass';end if;checks:=checks+1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'aal','aal2')::text,true);
 p:=nimena_v2.subscription_test_reserve();ref:=p->>'reference';amount:=(p->>'amount_kobo')::bigint;
 if ref !~ '^NIMSUBTEST-[a-f0-9]{32}$' or amount<>800000 or p->>'fresh'<>'true' then raise exception 'Invalid invoice';end if;checks:=checks+1;
 p:=nimena_v2.subscription_test_reserve();if p->>'reference' is distinct from ref or p->>'fresh'<>'false' then raise exception 'Duplicate invoice';end if;checks:=checks+1;
 if not nimena_v2.subscription_test_finish_init(ref,'https://checkout.paystack.com/rollback_fixture') then raise exception 'Initialization failed';end if;checks:=checks+1;
 denied:=false;begin perform nimena_v2.subscription_test_record(ref,'90000000000000000002',1,'NGN','test','success',mail,now());exception when others then if sqlerrm='Subscription payment verification mismatch' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Amount mismatch accepted';end if;checks:=checks+1;
 denied:=false;begin perform nimena_v2.subscription_test_record(ref,'90000000000000000002',amount,'NGN','live','success',mail,now());exception when others then if sqlerrm='Subscription payment verification mismatch' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Live charge accepted';end if;checks:=checks+1;
 denied:=false;begin perform nimena_v2.subscription_test_record(ref,'90000000000000000002',amount,'NGN','test','success','wrong@example.invalid',now());exception when others then if sqlerrm='Subscription payment verification mismatch' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Payer mismatch accepted';end if;checks:=checks+1;
 ok:=nimena_v2.subscription_test_record(ref,'90000000000000000002',amount,'NGN','test','failed',mail,null);
 if not ok or exists(select 1 from nimena_v2.subscription_test_invoices where reference=ref and receipt_reference is not null) then raise exception 'Failed payment issued receipt';end if;checks:=checks+1;
 if not nimena_v2.subscription_test_record(ref,'90000000000000000002',amount,'NGN','test','abandoned',mail,null) then raise exception 'Abandoned state not recorded';end if;checks:=checks+1;
 if not nimena_v2.subscription_test_record(ref,'90000000000000000002',amount,'NGN','test','success',mail,now()) then raise exception 'Mock success not recorded';end if;
 select receipt_reference into receipt from nimena_v2.subscription_test_invoices where reference=ref and state='verified';
 if receipt is null then raise exception 'Receipt missing';end if;checks:=checks+1;
 ok:=nimena_v2.subscription_test_record(ref,'90000000000000000002',amount,'NGN','test','success',mail,now());
 if not ok or (select receipt_reference from nimena_v2.subscription_test_invoices where reference=ref) is distinct from receipt then raise exception 'Receipt idempotency failed';end if;checks:=checks+1;
 ok:=nimena_v2.subscription_test_record(ref,'90000000000000000002',amount,'NGN','test','reversed',mail,now());
 if not ok or (select state from nimena_v2.subscription_test_invoices where reference=ref)<>'reversed' then raise exception 'Reversal failed';end if;checks:=checks+1;
 if nimena_v2.subscription_test_record(ref,'90000000000000000002',amount,'NGN','test','success',mail,now()) then raise exception 'Reversed settlement restored';end if;checks:=checks+1;
 perform set_config('request.jwt.claim.sub',stranger::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',stranger,'aal','aal2')::text,true);
 if jsonb_array_length(nimena_v2.subscription_test_status(ref))<>0 then raise exception 'Other member invoice exposed';end if;checks:=checks+1;
 denied:=false;begin perform nimena_v2.subscription_test_finance();exception when others then if sqlerrm='Authorized Finance or Auditor MFA required' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Finance access bypass';end if;checks:=checks+1;
 if has_function_privilege('authenticated','public.v2_subscription_test_record(text,text,bigint,text,text,text,text,timestamptz)','execute') or has_function_privilege('anon','public.v2_subscription_test_reserve()','execute') or has_table_privilege('authenticated','nimena_v2.subscription_test_invoices','select') then raise exception 'Grant failure';end if;checks:=checks+1;
 if exists(select 1 from nimena_v2.clearances where case_id=c) or exists(select 1 from nimena_v2.directory where user_id=u) or exists(select 1 from nimena_v2.invoices where case_id=c) then raise exception 'Sandbox affected institutional records';end if;checks:=checks+1;
 raise exception using errcode='P9001',message='SUBSCRIPTION_ROLLBACK_SUCCESS';
 exception when sqlstate 'P9001' then
 if sqlerrm<>'SUBSCRIPTION_ROLLBACK_SUCCESS' then raise;end if;
 perform set_config('nimena.test.subscription_payments',checks::text,true);
 end;
 if exists(select 1 from auth.users where id in (u,stranger)) or exists(select 1 from nimena_v2.subscription_test_invoices where user_id=u) then raise exception 'Fixture rollback failed';end if;
end $test$;
select current_setting('nimena.test.subscription_payments',true) as passed_checks,(select count(*) from nimena_v2.subscription_test_invoices) as retained_sandbox_invoices,(select count(*) from nimena_v2.subscription_policies where enabled) as enabled_policies;
