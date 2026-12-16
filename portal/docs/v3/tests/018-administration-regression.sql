-- Execute after SQL 018 in the isolated test database. No actor/role grants or real institutional data.
begin;
do $test$
declare r text;t text;s text;none_id uuid:='00000000-0000-0000-0000-000000000000';
begin
 if nimena_v3_config.admin_access(none_id,'admin') or nimena_v3_config.admin_access(none_id,'auditor') then raise exception 'Unknown actor permitted';end if;
 foreach t in array array['directory_holds','admin_events','configuration_requests'] loop
 if not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='nimena_v3_config' and c.relname=t and c.relrowsecurity) then raise exception 'Missing RLS: %',t;end if;
 foreach r in array array['anon','authenticated','service_role'] loop
 if has_table_privilege(r,'nimena_v3_config.'||t,'select') or has_table_privilege(r,'nimena_v3_config.'||t,'insert') or has_table_privilege(r,'nimena_v3_config.'||t,'update') or has_table_privilege(r,'nimena_v3_config.'||t,'delete') then raise exception 'Direct admin access: % %',r,t;end if;
 end loop;end loop;
 foreach s in array array['admin_access(uuid,text)','admin_dispatch(text,jsonb)'] loop
 foreach r in array array['anon','authenticated','service_role'] loop
 if has_function_privilege(r,'nimena_v3_config.'||s,'execute') then raise exception 'Unexpected helper grant: % %',r,s;end if;
 end loop;end loop;
end$test$;
rollback;
-- Authenticated fixture acceptance cases:
-- Existing admin with explicit dual test actor + MFA can list and export; applicant, unassigned account, revoked admin and AAL1 cannot.
-- Read-only auditor can list/export but cannot assign, place holds or create configuration requests.
-- Assign only existing authorised current appointment appropriate to case grade, never owner/self/sponsor.
-- Wrong reviewer body, stale revision, revoked appointment and draft case denied.
-- Removing Committee/Board assignment disables reviewer access; log previous and new state.
-- Hold blocks professional sponsor clearance, removal does not bypass standing or consent.
-- Requests never mutate operative tariffs, appointments, official register, evidence, payment or certificate.
-- No raw evidence, OTP, secret, private sponsor comments or beneficiary email in reports.
-- CSV export repeats authorization and limits to selected page, escapes formula cells.
