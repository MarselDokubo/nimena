begin;
do $verify$ declare a uuid;r jsonb;blocked boolean:=false;begin
 if (select count(*) from nimena_v3_config.institutional_policy)<>17 or exists(select 1 from nimena_v3_config.institutional_policy p cross join lateral unnest(p.evidence_criteria||p.professional_criteria) k where not exists(select 1 from nimena_v3_config.route_fields f where f.rule_version=p.rule_version and f.route_code=p.route_code and f.field_key=k) and not (p.route_code like 'CM%' and exists(select 1 from nimena_v3_config.competence_domains x where x.code=k))) then raise exception 'Invalid criterion mapping';end if;
 select user_id into strict a from nimena_v3_config.actors where role='admin' and enabled;
 perform set_config('request.jwt.claim.sub',a::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal1')::text,true);
 begin perform public.v3_isolated_workspace('release_readiness','{}');exception when others then blocked:=true;end;
 if not blocked then raise exception 'MFA missing';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','aal','aal2')::text,true);
 r:=public.v3_isolated_workspace('release_readiness','{}');if r->>'policies_prepared'<>'17' or r->>'policies_enabled'<>'0' or r->>'cm3_methods'<>'0' then raise exception 'Unexpected readiness values';end if;
 if has_function_privilege('authenticated','nimena_v3_config.release_readiness()','execute') then raise exception 'Direct access';end if;
end $verify$;
select 'PASS: route mapping and release-readiness permissions' as result;
rollback;
