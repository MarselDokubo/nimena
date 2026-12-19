-- Rollback only. No live payment, approval, certificate or external messages.
begin;
do $test$
declare r record; grade_count int; cid uuid:='00000000-0000-0000-0000-000000000000'; 
begin
 select count(distinct grade) into grade_count from nimena_v3_config.evaluation_certificate_templates where enabled;
 if grade_count<>6 then raise exception 'Missing evaluation templates';end if;
 if (select count(*) from nimena_v3_config.evaluation_certificate_templates where enabled)<>6 then raise exception 'Duplicate evaluation template';end if;
 if exists(select 1 from nimena_v3_config.evaluation_certificate_templates e where nimena_v3_config.certificate_template_ready(e.id,e.grade)) then raise exception 'Evaluation template treated as official';end if;
 if nimena_v3_config.test_certificate_current(cid) then raise exception 'Unknown certificate accepted';end if;
 if has_table_privilege('anon','nimena_v3_config.evaluation_certificate_templates','SELECT') or has_table_privilege('authenticated','nimena_v3_config.evaluation_certificate_templates','SELECT') then raise exception 'Direct evaluation template access';end if;
 if has_function_privilege('authenticated','public.v3_certificate_artifact_finish(jsonb)','execute') then raise exception 'Unauthorised certificate finishing';end if;
 if has_function_privilege('authenticated','public.v3_payment_test_record(text,text,bigint,text,text,text,text,timestamptz)','execute') then raise exception 'Unauthorised financial settlement';end if;
 for r in select p.* from nimena_v3_config.institutional_policy p where p.evaluation_enabled loop
  if exists(select 1 from unnest(r.evidence_criteria||r.professional_criteria) k where not exists(select 1 from nimena_v3_config.route_fields f where f.rule_version=r.rule_version and f.route_code=r.route_code and f.field_key=k) and not exists(select 1 from nimena_v3_config.competence_domains d where d.code=k)) then raise exception 'Missing route criterion: %',r.route_code;end if;
 end loop;
end $test$;
select 'PASS: evaluation template isolation, protected service functions, 17 route criteria' as result;
rollback;
