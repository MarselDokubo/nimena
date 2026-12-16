-- Execute after 001 and 002 in a rollback-only transaction.
do $$
declare row1 jsonb:= '{"kind":"Sea","source_start":"2020-01-01","source_end":"2021-12-31","start":"2020-01-01","end":"2021-12-31","eligible":24,"senior":12,"asset":"Demo vessel","role":"Engineering duties","evidence":"DEMO-E1","working":"Verified month working","senior_working":"Verified subset","verification":"Controlled fixture","verified":"yes"}';
 row2 jsonb:='{"kind":"Shore","source_start":"2022-01-01","source_end":"2022-12-31","start":"2022-01-01","end":"2022-12-31","eligible":12,"senior":0,"asset":"Demo facility","role":"Technical duties","evidence":"DEMO-E2","working":"Verified month working","verification":"Controlled fixture","verified":"yes","comparable":"yes"}';
 base jsonb:='{"anchor":"2019-12-31","cutoff":"2023-01-01","anchor_evidence":"DEMO-COC","method":"Reviewer fixture"}'; got jsonb; failed boolean; n integer:=0;
begin
 got:=nimena_v3_config.cm3_calculate(base||jsonb_build_object('rows',jsonb_build_array(row1,row2)));
 if got->>'status'<>'TIME THRESHOLDS MET' or (got->>'total')::numeric<>36 then raise exception 'baseline'; end if;n:=n+1;
 got:=nimena_v3_config.cm3_calculate(base||jsonb_build_object('rows',jsonb_build_array(row1||'{"eligible":23}'::jsonb,row2||'{"eligible":13}'::jsonb)));
 if got->>'status'<>'TIME THRESHOLDS NOT MET' or (got->>'shore_credit')::numeric<>12 then raise exception 'cap';end if;n:=n+1;
 got:=nimena_v3_config.cm3_calculate(base||jsonb_build_object('rows',jsonb_build_array(row1||'{"senior":11.999}'::jsonb,row2)));
 if got->>'status'<>'TIME THRESHOLDS NOT MET' then raise exception 'precision';end if;n:=n+1;
 got:=nimena_v3_config.cm3_calculate(base||'{"rows":[]}'::jsonb);if got->>'status'<>'PENDING' then raise exception 'pending';end if;n:=n+1;
 failed:=false;begin perform nimena_v3_config.cm3_calculate(base||jsonb_build_object('rows',jsonb_build_array(row1,row1)));exception when others then failed:=true;end;if not failed then raise exception 'overlap';end if;n:=n+1;
 failed:=false;begin perform nimena_v3_config.cm3_calculate(base||jsonb_build_object('rows',jsonb_build_array(row1||'{"senior":25}'::jsonb)));exception when others then failed:=true;end;if not failed then raise exception 'subset';end if;n:=n+1;
 failed:=false;begin perform nimena_v3_config.cm3_calculate(base||jsonb_build_object('rows',jsonb_build_array(row2||'{"senior":1}'::jsonb)));exception when others then failed:=true;end;if not failed then raise exception 'shore subset';end if;n:=n+1;
 failed:=false;begin perform nimena_v3_config.cm3_calculate(base||jsonb_build_object('rows',jsonb_build_array(row1||'{"verified":"no"}'::jsonb)));exception when others then failed:=true;end;if not failed then raise exception 'verification';end if;n:=n+1;
 failed:=false;begin perform nimena_v3_config.cm3_calculate(base||'{"anchor":"2020-02-01"}'::jsonb||jsonb_build_object('rows',jsonb_build_array(row1)));exception when others then failed:=true;end;if not failed then raise exception 'anchor';end if;n:=n+1;
 if cardinality(nimena_v3_config.validate_intake('GM2','{"name":"Demo","contact":"fictional","declaration":"accepted","coc":"x","issuer":"x","validity":"x","anchor":"x","coc_evidence":"x","training":"x","duties":"x"}',true))<>0 then raise exception 'GM2 training alternative';end if;n:=n+1;
 if cardinality(nimena_v3_config.validate_intake('GM2','{"name":"Demo","contact":"fictional","declaration":"accepted","coc":"x","issuer":"x","validity":"x","anchor":"x","coc_evidence":"x","service":"x","duties":"x"}',true))<>0 then raise exception 'GM2 service alternative';end if;n:=n+1;
 if cardinality(nimena_v3_config.validate_intake('GM2','{"name":"Demo","contact":"fictional","declaration":"accepted","coc":"x","issuer":"x","validity":"x","anchor":"x","coc_evidence":"x","duties":"x"}',true))=0 then raise exception 'GM2 neither';end if;n:=n+1;
 if cardinality(nimena_v3_config.validate_intake('ST1','{"coc":"x"}',false))=0 then raise exception 'irrelevant field';end if;n:=n+1;
 if cardinality(nimena_v3_config.validate_intake('ST1','{}',true))=0 then raise exception 'missing fields';end if;n:=n+1;
 if has_table_privilege('authenticated','nimena_v3_config.intake_cases','SELECT') or has_function_privilege('anon','public.v3_isolated_workspace(text,jsonb)','EXECUTE') then raise exception 'direct access';end if;n:=n+1;
 failed:=false;begin perform nimena_v3_config.dispatch('catalog','{}');exception when insufficient_privilege then failed:=true;end;if not failed then raise exception 'unauthenticated dispatch';end if;n:=n+1;
 raise notice 'Phase 2: % checks passed',n;
end $$;
