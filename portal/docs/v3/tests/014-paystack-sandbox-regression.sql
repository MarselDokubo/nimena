-- Run after 009–014 on the test copy. Read-only regression assertions.
begin;
do $test$
declare r text;
begin
 if nimena_v3_config.payment_test_clear('00000000-0000-0000-0000-000000000000') then raise exception 'Unknown case cleared sandbox gate';end if;
 foreach r in array array['anon','authenticated'] loop
 if has_function_privilege(r,'public.v3_payment_test_finish(text,text)','execute') or has_function_privilege(r,'public.v3_payment_test_record(text,text,bigint,text,text,text,text,timestamptz)','execute') then raise exception 'Untrusted settlement access: %',r;end if;
 if has_table_privilege(r,'nimena_v3_config.payment_test_attempts','select') or has_table_privilege(r,'nimena_v3_config.payment_test_attempts','insert') then raise exception 'Direct payment ledger access: %',r;end if;
 end loop;
 if not has_function_privilege('service_role','public.v3_payment_test_record(text,text,bigint,text,text,text,text,timestamptz)','execute') then raise exception 'Provider recording unavailable';end if;
 if not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='nimena_v3_config' and c.relname='payment_test_attempts' and c.relrowsecurity) then raise exception 'Missing ledger RLS';end if;
end$test$;
rollback;
-- Authenticated acceptance: owned locked revision only; repeated reserve same reference;
-- wrong amount/currency/email/domain or foreign reference rejected; reversal holds gate;
-- stale revision and correction never clear; no test write to real fee clearance;
-- test checkout return and manual verification using actual Paystack sandbox.
