
-- Rollback-only controlled registration and fee-invoice regression.
do $test$
declare u uuid:=gen_random_uuid(); other_user uuid:=gen_random_uuid(); f uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); mail text; ref text; a_ref text; receipt text; x jsonb; ok boolean; denied boolean; checks integer:=0;
begin
 begin
 mail:='nimena-fee-fixture-'||u::text||'@example.invalid';
 insert into auth.users(id,email,email_confirmed_at,aud,role,created_at,updated_at) values
 (u,mail,now(),'authenticated','authenticated',now(),now()),
 (other_user,'nimena-fee-fixture-'||other_user::text||'@example.invalid',null,'authenticated','authenticated',now(),now()),
 (f,'nimena-fee-fixture-'||f::text||'@example.invalid',now(),'authenticated','authenticated',now(),now());
 if nimena_v2.enroll_confirmed_test_signup(other_user,'test-2026-12-10') then raise exception 'Unconfirmed email enrolled';end if;checks:=checks+1;
 if not nimena_v2.enroll_confirmed_test_signup(u,'test-2026-12-10') then raise exception 'Confirmed applicant enrollment failed';end if;checks:=checks+1;
 if not exists(select 1 from nimena_v2.operations_audit where actor_id=u and action='confirmed_test_registration' and details->>'privacy_version'='test-2026-12-10') then raise exception 'Privacy acknowledgment missing';end if;checks:=checks+1;
 update nimena_v2.test_access set enabled=false where user_id=u;
 if nimena_v2.enroll_confirmed_test_signup(u,'test-2026-12-10') then raise exception 'Disabled account reenabled';end if;checks:=checks+1;
 update nimena_v2.test_access set enabled=true where user_id=u;
 update auth.users set email_confirmed_at=now() where id=other_user;
 if not nimena_v2.enroll_confirmed_test_signup(other_user,'test-2026-12-10') then raise exception 'Other test applicant enrollment failed';end if;
 insert into nimena_v2.test_access(user_id,enabled) values(f,true) on conflict(user_id) do update set enabled=true;
 insert into nimena_v2.cases(id,applicant_id,initiator_id,grade,route,intake,stage,test_only) values(c,u,u,'graduate','GM1','application','draft',true);
 insert into nimena_v2.versions(case_id,version,snapshot) values(c,1,'{}'::jsonb);
 perform set_config('request.jwt.claim.sub',u::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'aal','aal1')::text,true);
 x:=nimena_v2.case_fee_test_workspace(c,1);
 if (x->0->>'amount_kobo')::bigint<>500000 or (x->1->>'can_checkout')::boolean then raise exception 'Draft tariff/stage mismatch';end if;checks:=checks+1;
 denied:=false;begin perform nimena_v2.case_fee_test_reserve(c,1,'admission');exception when others then if sqlerrm='Fee not due at this stage' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Early admission invoice created';end if;checks:=checks+1;
 x:=nimena_v2.case_fee_test_reserve(c,1,'application');ref:=x->>'reference';
 if ref !~ '^NIMFEETEST-[a-f0-9]{32}$' or (x->>'amount_kobo')::bigint<>500000 or x->>'fresh'<>'true' then raise exception 'Fee invoice incorrect';end if;checks:=checks+1;
 x:=nimena_v2.case_fee_test_reserve(c,1,'application');if x->>'reference' is distinct from ref or x->>'fresh'<>'false' then raise exception 'Duplicate fee invoice';end if;checks:=checks+1;
 if not nimena_v2.case_fee_test_finish_init(ref,'https://checkout.paystack.com/rollback_fixture') then raise exception 'Init failed';end if;checks:=checks+1;
 denied:=false;begin perform nimena_v2.case_fee_test_record(ref,'90000000000000000009',1,'NGN','test','success',mail,now());exception when others then if sqlerrm='Case fee verification mismatch' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Incorrect amount accepted';end if;checks:=checks+1;
 denied:=false;begin perform nimena_v2.case_fee_test_record(ref,'90000000000000000009',500000,'NGN','live','success',mail,now());exception when others then if sqlerrm='Case fee verification mismatch' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Live domain accepted';end if;checks:=checks+1;
 denied:=false;begin perform nimena_v2.case_fee_test_record(ref,'90000000000000000009',500000,'NGN','test','success','wrong@example.invalid',now());exception when others then if sqlerrm='Case fee verification mismatch' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Incorrect payer accepted';end if;checks:=checks+1;
 ok:=nimena_v2.case_fee_test_record(ref,'90000000000000000009',500000,'NGN','test','failed',mail,null);
 if not ok or exists(select 1 from nimena_v2.case_fee_test_invoices where reference=ref and receipt_reference is not null) then raise exception 'Failed payment issued receipt';end if;checks:=checks+1;
 ok:=nimena_v2.case_fee_test_record(ref,'90000000000000000009',500000,'NGN','test','success',mail,now());
 select receipt_reference into receipt from nimena_v2.case_fee_test_invoices where reference=ref and state='verified';
 if not ok or receipt is null then raise exception 'Receipt missing';end if;checks:=checks+1;
 ok:=nimena_v2.case_fee_test_record(ref,'90000000000000000009',500000,'NGN','test','success',mail,now());
 if not ok or (select receipt_reference from nimena_v2.case_fee_test_invoices where reference=ref) is distinct from receipt then raise exception 'Duplicate receipt';end if;checks:=checks+1;
 insert into nimena_v2.versions(case_id,version,snapshot) values(c,2,'{}'::jsonb);
 update nimena_v2.cases set version=2 where id=c;
 x:=nimena_v2.case_fee_test_reserve(c,2,'application');if x->>'reference' is distinct from ref then raise exception 'Correction created another fee';end if;checks:=checks+1;
 update nimena_v2.cases set grade='associate',route='AM1' where id=c;
 denied:=false;begin perform nimena_v2.case_fee_test_reserve(c,2,'application');exception when others then if sqlerrm='Existing invoice needs Finance review after grade change' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Grade change allowed duplicate';end if;checks:=checks+1;
 update nimena_v2.cases set grade='graduate',route='GM1',stage='conditions' where id=c;
 denied:=false;begin perform nimena_v2.case_fee_test_reserve(c,2,'admission');exception when others then if sqlerrm='Fee not due at this stage' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Missing final-list gate ignored';end if;checks:=checks+1;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c,2,'final_list',f,'Rollback fixture only','{"fixture":true}');
 x:=nimena_v2.case_fee_test_reserve(c,2,'admission');a_ref:=x->>'reference';
 if a_ref=ref or (x->>'amount_kobo')::bigint<>500000 then raise exception 'Admission invoice not separate';end if;checks:=checks+1;
 insert into nimena_v2.appointments(user_id,office,authority,starts_at) values(f,'finance','V2 controlled test appointment only; no institutional authority',now()-interval '1 hour');
 insert into nimena_v2.assignments(case_id,office,user_id) values(c,'finance',f);
 perform set_config('request.jwt.claim.sub',f::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',f,'aal','aal2')::text,true);
 x:=nimena_v2.case_fee_test_workspace(c,2);
 if x->0->'invoice'->>'receipt_reference' is distinct from receipt or (x->1->>'can_checkout')::boolean then raise exception 'Finance visibility/control failed';end if;checks:=checks+1;
 perform set_config('request.jwt.claim.sub',other_user::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',other_user,'aal','aal2')::text,true);
 denied:=false;begin perform nimena_v2.case_fee_test_workspace(c,2);exception when others then if sqlerrm='Owned application or assigned Finance required' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Unauthorized fee record exposed';end if;checks:=checks+1;
 ok:=nimena_v2.case_fee_test_record(ref,'90000000000000000009',500000,'NGN','test','reversed',mail,now());
 if not ok or (select state from nimena_v2.case_fee_test_invoices where reference=ref)<>'reversed' then raise exception 'Reversal not recorded';end if;checks:=checks+1;
 if nimena_v2.case_fee_test_record(ref,'90000000000000000009',500000,'NGN','test','success',mail,now()) then raise exception 'Reversed payment restored';end if;checks:=checks+1;
 if (nimena_v2.case_fee_test_tariff('fellow','application')).amount_kobo<>2500000 or (nimena_v2.case_fee_test_tariff('fellow','admission')).amount_kobo<>50000000 or (nimena_v2.case_fee_test_tariff('honorary','admission')).id is not null then raise exception 'Fellow/Honorary mapping failed';end if;checks:=checks+1;
 if has_function_privilege('authenticated','public.v2_case_fee_test_record(text,text,bigint,text,text,text,text,timestamptz)','execute') or has_function_privilege('anon','public.v2_case_fee_test_reserve(uuid,integer,text)','execute') or has_table_privilege('authenticated','nimena_v2.case_fee_test_invoices','select') then raise exception 'Unsafe fee permissions';end if;checks:=checks+1;
 if exists(select 1 from nimena_v2.invoices where case_id=c) or exists(select 1 from nimena_v2.register where case_id=c) or exists(select 1 from nimena_v2.clearances where case_id=c and kind in ('initial_finance','final_finance')) then raise exception 'Sandbox affected institutional records';end if;checks:=checks+1;
 raise exception using errcode='P9001',message='CASE_FEE_ROLLBACK_SUCCESS';
 exception when sqlstate 'P9001' then
 if sqlerrm<>'CASE_FEE_ROLLBACK_SUCCESS' then raise;end if;
 perform set_config('nimena.test.case_fee',checks::text,true);
 end;
 if exists(select 1 from auth.users where id in (u,other_user,f)) or exists(select 1 from nimena_v2.case_fee_test_invoices where case_id=c) then raise exception 'Fixture rollback failed';end if;
end $test$;
select current_setting('nimena.test.case_fee',true) as passed_checks,(select count(*) from nimena_v2.case_fee_test_invoices) as retained_fee_invoices,(select count(*) from nimena_v2.tariffs where enabled) as live_tariffs;
