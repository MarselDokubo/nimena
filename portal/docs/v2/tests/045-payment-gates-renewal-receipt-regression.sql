
-- Rollback-only sandbox gate, upgrade, renewal and receipt checks.
do $test$
declare u uuid:=gen_random_uuid(); f uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); m uuid:=gen_random_uuid(); ref text; a_ref text; sub_ref text; email text; x jsonb; checks integer:=0; denied boolean; ok boolean; n integer; d date:=(now() at time zone 'Africa/Lagos')::date;
begin
 begin
 email:='nimena-finance-fixture-'||u::text||'@example.invalid';
 insert into auth.users(id,email,email_confirmed_at,aud,role,created_at,updated_at) values(u,email,now(),'authenticated','authenticated',now(),now()),(f,'nimena-finance-fixture-'||f::text||'@example.invalid',now(),'authenticated','authenticated',now(),now());
 insert into nimena_v2.test_access(user_id,enabled) values(u,true),(f,true) on conflict(user_id) do update set enabled=true;
 insert into nimena_v2.cases(id,applicant_id,initiator_id,grade,route,intake,stage,test_only) values(c,u,u,'graduate','GM1','application','draft',true),(m,u,u,'student','ST1','application','active',true);
 insert into nimena_v2.versions(case_id,version,snapshot) values(c,1,'{}'),(m,1,'{}');
 insert into nimena_v2.register(user_id,membership_number,grade,case_id,effective_date,approved_at) values(u,'TEST-V2-RENEW-'||u::text,'student',m,d-400,now());
 perform set_config('request.jwt.claim.sub',u::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'aal','aal2')::text,true);
 denied:=false;begin update nimena_v2.cases set stage='submitted' where id=c;exception when others then if sqlerrm='Verified sandbox application fee required' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Submission gate bypass';end if;checks:=checks+1;
 x:=nimena_v2.case_fee_test_reserve(c,1,'application');ref:=x->>'reference';
 if nimena_v2.test_receipt(ref) is not null then raise exception 'Unpaid receipt accessible';end if;checks:=checks+1;
 ok:=nimena_v2.case_fee_test_record(ref,'90000000000000000111',500000,'NGN','test','success',email,now());
 if not ok or nimena_v2.test_receipt(ref)->>'receipt' is null then raise exception 'Verified receipt unavailable';end if;checks:=checks+1;
 update nimena_v2.cases set stage='submitted' where id=c;
 update nimena_v2.cases set stage='conditions' where id=c;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c,1,'final_list',f,'Rollback fixture only','{"fixture":true}');
 denied:=false;begin insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c,1,'final_finance',f,'Rollback fixture only','{"fixture":true}');exception when others then if sqlerrm='Both sandbox fee receipts must be verified before Finance clearance' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Finance gate bypass';end if;checks:=checks+1;
 denied:=false;begin update nimena_v2.cases set stage='active' where id=c;exception when others then if sqlerrm='Verified sandbox admission or upgrade fee required' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Activation gate bypass';end if;checks:=checks+1;
 x:=nimena_v2.case_fee_test_reserve(c,1,'admission');a_ref:=x->>'reference';
 if (select fee_code from nimena_v2.case_fee_test_invoices where reference=a_ref)<>'PROVISIONAL_UPGRADE' then raise exception 'Upgrade tariff missing';end if;checks:=checks+1;
 if not nimena_v2.case_fee_test_record(a_ref,'90000000000000000112',500000,'NGN','test','success',email,now()) then raise exception 'Upgrade verification failed';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c,1,'final_finance',f,'Rollback fixture only','{"fixture":true}');
 if not nimena_v2.has_clearance(c,1,'final_finance') then raise exception 'Paid finance clearance blocked';end if;checks:=checks+1;
 if not nimena_v2.case_fee_test_record(a_ref,'90000000000000000112',500000,'NGN','test','reversed',email,now()) then raise exception 'Reversal failed';end if;
 if nimena_v2.has_clearance(c,1,'final_finance') or nimena_v2.test_receipt(a_ref) is not null then raise exception 'Reversal not reflected';end if;checks:=checks+1;
 denied:=false;begin update nimena_v2.cases set stage='active' where id=c;exception when others then if sqlerrm='Verified sandbox admission or upgrade fee required' then denied:=true;else raise;end if;end;
 if not denied then raise exception 'Reversed fee activation bypass';end if;checks:=checks+1;
 perform nimena_v2.generate_subscription_test_invoices();
 select reference into sub_ref from nimena_v2.subscription_test_invoices where user_id=u and state='unpaid';
 if sub_ref is null then raise exception 'Automatic renewal invoice missing';end if;checks:=checks+1;
 perform nimena_v2.generate_subscription_test_invoices();
 if (select count(*) from nimena_v2.subscription_test_invoices where user_id=u)<>1 then raise exception 'Duplicate scheduled invoice';end if;checks:=checks+1;
 x:=nimena_v2.subscription_test_reserve();
 if x->>'reference' is distinct from sub_ref or x->>'fresh'<>'true' or x->>'state'<>'initializing' or (x->>'amount_kobo')::bigint<>300000 then raise exception 'Pre-generated invoice checkout failed';end if;checks:=checks+1;
 x:=nimena_v2.subscription_test_reserve();if x->>'fresh'<>'false' then raise exception 'Repeated initialization';end if;checks:=checks+1;
 if not nimena_v2.subscription_test_record(sub_ref,'90000000000000000113',300000,'NGN','test','success',email,now()) then raise exception 'Subscription verification failed';end if;
 if nimena_v2.test_receipt(sub_ref)->>'receipt' is null then raise exception 'Subscription receipt missing';end if;checks:=checks+1;
 perform set_config('request.jwt.claim.sub',f::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',f,'aal','aal2')::text,true);
 if nimena_v2.test_receipt(ref) is not null or nimena_v2.test_receipt(sub_ref) is not null then raise exception 'Other users receipt exposed';end if;checks:=checks+1;
 if has_function_privilege('anon','public.v2_test_receipt(text)','execute') or has_function_privilege('authenticated','nimena_v2.generate_subscription_test_invoices()','execute') then raise exception 'Unsafe grants';end if;checks:=checks+1;
 if exists(select 1 from nimena_v2.invoices where case_id in (c,m)) or exists(select 1 from nimena_v2.directory where user_id=u) then raise exception 'Official finance or directory changed';end if;checks:=checks+1;
 raise exception using errcode='P9001',message='GATE_TEST_ROLLBACK_SUCCESS';
 exception when sqlstate 'P9001' then
 if sqlerrm<>'GATE_TEST_ROLLBACK_SUCCESS' then raise;end if;
 perform set_config('nimena.test.gates',checks::text,true);
 end;
 if exists(select 1 from auth.users where id in (u,f)) then raise exception 'Fixture rollback failed';end if;
end $test$;
select current_setting('nimena.test.gates',true) as passed_checks, (select count(*) from nimena_v2.case_fee_test_invoices) as retained_fee_invoices,(select count(*) from nimena_v2.subscription_test_invoices) as retained_subscription_invoices;
