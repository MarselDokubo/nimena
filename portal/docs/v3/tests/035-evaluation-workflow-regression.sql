begin;
do $test$ declare c uuid;g jsonb;r jsonb;begin
if (select count(*) from nimena_v3_config.institutional_policy where evaluation_enabled)<>17 or exists(select 1 from nimena_v3_config.institutional_policy where enabled) then raise exception 'Evaluation/acceptance distinction lost';end if;
if (select count(*) from nimena_v3_config.cm3_methods where evaluation_enabled)<>1 or exists(select 1 from nimena_v3_config.cm3_methods where enabled) then raise exception 'CM3 scope incorrect';end if;
for c in select id from nimena_v3_config.intake_cases where rule_version='AGM-2026-12-12-v1' loop
g:=nimena_v3_config.institutional_gates(c);if g->>'policy' is distinct from 'true' or g->>'policy_scope' is distinct from 'evaluation' then raise exception 'Evaluation policy not available';end if;
if g->>'actual_fee_clearance'='true' and exists(select 1 from nimena_v3_config.intake_cases where id=c and grade<>'honorary') then raise exception 'Unexpected actual payment clearance';end if;
end loop;
r:=nimena_v3_config.release_readiness();if r->>'policies_evaluation'<>'17' or r->>'policies_enabled'<>'0' or r->>'cm3_evaluation_methods'<>'1' or r->>'cm3_methods'<>'0' then raise exception 'Readiness reporting incorrect';end if;
end $test$;
rollback;
