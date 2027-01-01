-- Controlled V3 SQL assertions. Execute on an isolated test database AFTER migrations 009–017.
-- These checks are not a substitute for actual provider, role, browser and policy acceptance tests.
begin;
do $test$
declare r text; t text; signature text; unknown_case uuid:='00000000-0000-0000-0000-000000000000';
begin
 if nimena_v3_config.test_final_list_clear(unknown_case) then raise exception 'Unknown case final-list clearance';end if;
 if exists(select 1 from nimena_v3_config.test_fee_options(unknown_case)) then raise exception 'Unknown case fee options';end if;
 if nimena_v3_config.test_payment_packet(unknown_case)<>'[]'::jsonb then raise exception 'Unknown case payment packet';end if;
 if nimena_v3_config.test_finance_current(unknown_case) then raise exception 'Unknown case finance clearance';end if;
 if nimena_v3_config.test_register_current(unknown_case) then raise exception 'Unknown case active register';end if;
 if nimena_v3_config.certificate_template_ready(unknown_case,'student') then raise exception 'Unknown template ready';end if;
 foreach t in array array['test_finance_reconciliations','test_register','test_certificate_drafts','test_certificate_events'] loop
  if not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='nimena_v3_config' and c.relname=t and c.relrowsecurity) then raise exception 'RLS missing: %',t;end if;
  foreach r in array array['anon','authenticated','service_role'] loop
   if has_table_privilege(r,'nimena_v3_config.'||t,'select') or has_table_privilege(r,'nimena_v3_config.'||t,'insert') or has_table_privilege(r,'nimena_v3_config.'||t,'update') or has_table_privilege(r,'nimena_v3_config.'||t,'delete') then raise exception 'Unexpected direct privilege: % %',r,t;end if;
  end loop;
 end loop;
 foreach signature in array array['test_final_list_clear(uuid)','test_fee_options(uuid)','test_payment_packet(uuid)','test_finance_current(uuid)','test_register_current(uuid)','post_approval_dispatch(text,jsonb)','certificate_template_ready(uuid,text)','certificate_dispatch(text,jsonb)'] loop
  foreach r in array array['anon','authenticated','service_role'] loop
   if has_function_privilege(r,'nimena_v3_config.'||signature,'execute') then raise exception 'Unexpected helper grant: % %',r,signature;end if;
  end loop;
 end loop;
 if not exists(select 1 from pg_indexes where schemaname='nimena_v3_config' and tablename='test_register' and indexdef like '%UNIQUE% (user_id)%') then raise exception 'Missing unique member identity';end if;
 if not exists(select 1 from pg_indexes where schemaname='nimena_v3_config' and tablename='test_register' and indexdef like '%UNIQUE% (case_id)%') then raise exception 'Missing unique case';end if;
end$test$;
rollback;
-- Positive and negative authenticated fixture tests to execute separately:
-- 1. Before exact final-list approval, admission/subscription cannot reserve a transaction.
-- 2. After approval, only the correct grade's three sandbox codes are available.
-- 3. Duplicate requests reuse the active transaction; wrong amount, currency, payer, reference or live domain rejected.
-- 4. No Finance reconciliation with unpaid/reversed/stale fees; no activation by applicant or Finance actor.
-- 5. Assigned independent Secretariat with exact Finance/list/conditions packet creates one TEST-V3 number.
-- 6. Existing V2 member or prior test register blocks duplicate/new number creation; no production register mutation.
-- 7. Reversal or revised gate holds test record and blocks new certificate preparation.
-- 8. Unapproved or wrong-grade certificate template blocks draft creation; current assigned Secretariat can prepare only approved template metadata.
-- 9. Separate assigned National Chairman MFA queue can return exact draft version; stale/wrong-office/foreign-case requests rejected.
-- 10. Staff specimen is watermarked and unsigned; applicant cannot download; no actual issuance or endorsement.
