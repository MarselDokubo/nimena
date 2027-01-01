-- 035: explicit controlled evaluation activation, distinct from formal acceptance.
begin;
alter table nimena_v3_config.institutional_policy add column evaluation_enabled boolean not null default false;
alter table nimena_v3_config.cm3_methods add column evaluation_enabled boolean not null default false;
update nimena_v3_config.institutional_policy set evaluation_enabled=true where rule_version='AGM-2026-12-12-v1' and not enabled;
update nimena_v3_config.cm3_methods set evaluation_enabled=true,description='Evaluation workbook baseline: reviewer enters eligible numeric months from verified service records; automatic aggregation only. Independent checker required. Exact date-to-month convention remains subject to confirmation.',authority_reference='Schedule 3 and supplied CM3 SOP; controlled evaluation configuration, not formal method acceptance' where rule_version='AGM-2026-12-12-v1' and method_code='MANUAL-VERIFIED-MONTHS-DRAFT' and not enabled;
CREATE OR REPLACE FUNCTION nimena_v3_config.cm3_dispatch(op text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid();c nimena_v3_config.intake_cases%rowtype;r nimena_v3_config.cm3_reports%rowtype;m nimena_v3_config.cm3_methods%rowtype;
 d jsonb;links jsonb:='[]';v jsonb;row_ids jsonb;entry jsonb;idx integer:=0;eid uuid;why text;
begin
 if op not in ('detail','cm3','cm3_verify') then return nimena_v3_config.lifecycle_dispatch(op,p);end if;
 d:=nimena_v3_config.lifecycle_dispatch('detail',jsonb_build_object('case_id',p->>'case_id'));
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if not found then raise exception 'Case unavailable';end if;
 if op='detail' then
  if c.route_code<>'CM3' or d->>'assigned' is distinct from 'true' then return d;end if;
  select * into r from nimena_v3_config.cm3_reports where case_id=c.id and case_revision=c.revision order by recorded_at desc,id desc limit 1;
  return d||jsonb_build_object('cm3_review',jsonb_build_object('clear',nimena_v3_config.cm3_signoff_current(c.id),
   'methods',(select coalesce(jsonb_agg(jsonb_build_object('code',method_code,'description',description,'authority',authority_reference,'second_checker_required',second_checker_required) order by method_code),'[]') from nimena_v3_config.cm3_methods where rule_version=c.rule_version and (enabled or evaluation_enabled)),
   'report',case when r.id is not null then to_jsonb(r) else null end,
   'can_verify',r.id is not null and nimena_v3_config.cm3_review_authorised(c.id,u) and exists(select 1 from nimena_v3_config.cm3_methods x where x.rule_version=c.rule_version and x.method_code=r.report->>'method' and (x.enabled or x.evaluation_enabled) and (not x.second_checker_required or r.reviewer_id<>u)),
   'anchor_options',(select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'criterion',e.criterion,'label',left(coalesce(e.metadata->>'original_filename',e.metadata->>'reference',e.id::text),150))),'[]') from nimena_v3_config.evidence_items e where e.case_id=c.id and e.case_revision=c.revision and nimena_v3_config.cm3_evidence_link(c.id,c.revision,e.id,'anchor') is not null),
   'service_options',(select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'criterion',e.criterion,'label',left(coalesce(e.metadata->>'original_filename',e.metadata->>'reference',e.id::text),150))),'[]') from nimena_v3_config.evidence_items e where e.case_id=c.id and e.case_revision=c.revision and nimena_v3_config.cm3_evidence_link(c.id,c.revision,e.id,'service') is not null)));
 end if;
 if c.route_code<>'CM3' or c.state<>'test_ready' or (p->>'revision')::int is distinct from c.revision
 or auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v3_config.cm3_review_authorised(c.id,u)
 or nimena_v3_config.institutional_stage(c.id,c.revision)<>'review' or not nimena_v3_config.professional_sponsorship_clear(c.id)
 or p->>'conflict_free' is distinct from 'yes' or exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing')) then raise exception 'Assigned independent CM3 review required';end if;
 if op='cm3' then
  if not exists(select 1 from nimena_v3_config.cm3_methods x where x.rule_version=c.rule_version and x.method_code=p->'report'->>'method' and (x.enabled or x.evaluation_enabled)) then raise exception 'Available month method required';end if;
  return nimena_v3_config.lifecycle_dispatch(op,p);
 end if;
 select * into r from nimena_v3_config.cm3_reports where case_id=c.id and case_revision=c.revision order by recorded_at desc,id desc limit 1;
 if not found or r.id is distinct from (p->>'report_id')::uuid or r.calculation->>'status' is distinct from 'TIME THRESHOLDS MET' then raise exception 'Exact current passing numerical report required';end if;
 select * into m from nimena_v3_config.cm3_methods where rule_version=c.rule_version and method_code=r.report->>'method' and (enabled or evaluation_enabled);
 if not found or (m.second_checker_required and r.reviewer_id=u) or not nimena_v3_config.cm3_review_authorised(c.id,r.reviewer_id) then raise exception 'Current approved method and designated checker required';end if;
 why:=btrim(coalesce(p->>'reason',''));
 if length(why) not between 3 and 4000 or p->>'working_checked' is distinct from 'yes' then raise exception 'Recorded independent evidence and working review required';end if;
 v:=nimena_v3_config.cm3_evidence_link(c.id,c.revision,(p->>'anchor_id')::uuid,'anchor');
 if v is null then raise exception 'Current accepted anchor evidence required';end if;
 links:=jsonb_build_array(v||jsonb_build_object('kind','anchor','period',0));
 row_ids:=p->'service_ids';
 if jsonb_typeof(row_ids) is distinct from 'array' or jsonb_array_length(row_ids)<>jsonb_array_length(r.report->'rows') then raise exception 'Link every service period';end if;
 for entry in select value from jsonb_array_elements(row_ids) loop
  idx:=idx+1;v:=nimena_v3_config.cm3_evidence_link(c.id,c.revision,(entry#>>'{}')::uuid,'service');
  if v is null then raise exception 'Current accepted evidence required for period %',idx;end if;
  links:=links||jsonb_build_array(v||jsonb_build_object('kind','service','period',idx));
 end loop;
 insert into nimena_v3_config.cm3_signoffs(report_id,reviewer_id,method_code,method_snapshot,evidence_links,reason) values(r.id,u,m.method_code,to_jsonb(m),links,why) returning id into eid;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'cm3_verification_recorded',eid);
 return jsonb_build_object('id',eid);
end$function$;
CREATE OR REPLACE FUNCTION nimena_v3_config.cm3_signoff_current(p_case uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare c nimena_v3_config.intake_cases%rowtype;r nimena_v3_config.cm3_reports%rowtype;s nimena_v3_config.cm3_signoffs%rowtype;m nimena_v3_config.cm3_methods%rowtype;link jsonb;
begin
 select * into c from nimena_v3_config.intake_cases where id=p_case;
 if not found then return false;end if;
 if c.route_code<>'CM3' then return true;end if;
 if c.state<>'test_ready' or exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing')) then return false;end if;
 select * into r from nimena_v3_config.cm3_reports where case_id=c.id and case_revision=c.revision order by recorded_at desc,id desc limit 1;
 if not found or r.calculation->>'status' is distinct from 'TIME THRESHOLDS MET' then return false;end if;
 select * into s from nimena_v3_config.cm3_signoffs where report_id=r.id order by recorded_at desc,id desc limit 1;
 if not found then return false;end if;
 select * into m from nimena_v3_config.cm3_methods where rule_version=c.rule_version and method_code=s.method_code and (enabled or evaluation_enabled);
 if not found or to_jsonb(m) is distinct from s.method_snapshot or r.report->>'method' is distinct from m.method_code
 or (m.second_checker_required and s.reviewer_id=r.reviewer_id)
 or not nimena_v3_config.cm3_review_authorised(c.id,s.reviewer_id) or not nimena_v3_config.cm3_review_authorised(c.id,r.reviewer_id) then return false;end if;
 if jsonb_array_length(s.evidence_links)<>jsonb_array_length(r.report->'rows')+1 then return false;end if;
 for link in select value from jsonb_array_elements(s.evidence_links) loop
  if nimena_v3_config.cm3_evidence_link(c.id,c.revision,(link->>'evidence_id')::uuid,link->>'kind') is distinct from (link-'kind'-'period') then return false;end if;
 end loop;
 return true;
end$function$;
CREATE OR REPLACE FUNCTION nimena_v3_config.institutional_gates(p_case uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare c nimena_v3_config.intake_cases%rowtype; pol nimena_v3_config.institutional_policy%rowtype; docs boolean:=false; merits boolean:=false; finance_ok boolean;
begin
 select * into c from nimena_v3_config.intake_cases where id=p_case;if not found then return '{}'::jsonb;end if;
 select * into pol from nimena_v3_config.institutional_policy where rule_version=c.rule_version and route_code=c.route_code and (enabled or evaluation_enabled);
 finance_ok:=c.grade='honorary' or exists(select 1 from nimena_v3_config.initial_payment_clearances pay
 join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code=pay.charge_code and t.basis=c.grade
 where pay.case_id=c.id and pay.case_revision=c.revision and pay.revoked_at is null and t.enabled and t.actual_commencement_on<=current_date
 and t.charge_code in ('A001','A002','A003','A004','A005') and t.amount_minor=pay.amount_minor and t.currency=pay.currency);
 if coalesce(pol.enabled,false) or coalesce(pol.evaluation_enabled,false) then
 docs:=not exists(select 1 from unnest(pol.evidence_criteria) k(criterion) where not exists(
 select 1 from nimena_v3_config.evidence_items e join lateral
 (select f.status,f.details from nimena_v3_config.evidence_findings f where f.evidence_id=e.id order by f.recorded_at desc,f.id desc limit 1) v on true
 where e.case_id=c.id and e.case_revision=c.revision and e.criterion=k.criterion and v.status='verified_accepted'
 and v.details @> '{"authenticity":"confirmed","validity":"confirmed","level_relevance":"satisfied","acceptance":"accepted"}'
 and (not(e.metadata?'storage_object_id') or e.metadata->>'scan_state'='clean')));
 merits:=not exists(select 1 from unnest(pol.professional_criteria) k(criterion) where not exists(
 select 1 from (select f.* from nimena_v3_config.professional_findings f where f.case_id=c.id and f.case_revision=c.revision and f.criterion=k.criterion order by f.recorded_at desc,f.id desc limit 1) f
 join nimena_v3_config.evidence_items e on e.id=f.evidence_id and e.case_id=c.id and e.case_revision=c.revision
 join lateral (select v.id,v.status from nimena_v3_config.evidence_findings v where v.evidence_id=e.id order by v.recorded_at desc,v.id desc limit 1) v on true
 where f.finding='M' and v.id=f.verification_id and v.status='verified_accepted'));
 end if;
 return jsonb_build_object('policy',coalesce(pol.enabled,false) or coalesce(pol.evaluation_enabled,false),'policy_scope',case when pol.enabled then 'accepted' when pol.evaluation_enabled then 'evaluation' else 'unconfigured' end,'initial_finance',nimena_v3_config.payment_test_clear(c.id),'actual_fee_clearance',finance_ok,'evidence',docs,'professional',merits,
 'sponsorship_or_nomination',case when c.grade='honorary' then nimena_v3_config.nomination_clear(c.id) else nimena_v3_config.professional_sponsorship_clear(c.id) end,
 'cm3_independent',nimena_v3_config.cm3_signoff_current(c.id),'revision_current',c.state='test_ready' and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing')));
end$function$;
CREATE OR REPLACE FUNCTION nimena_v3_config.release_readiness()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
select jsonb_build_object(
 'routes',(select count(*) from nimena_v3_config.route_profiles),
 'policies_prepared',(select count(*) from nimena_v3_config.institutional_policy),
 'policies_enabled',(select count(*) from nimena_v3_config.institutional_policy where enabled),'policies_evaluation',(select count(*) from nimena_v3_config.institutional_policy where evaluation_enabled),
 'policy_rows',(select coalesce(jsonb_agg(jsonb_build_object('route',p.route_code,'grade',r.grade,'evidence',p.evidence_criteria,'professional',p.professional_criteria,'accepted',p.enabled,'evaluation',p.evaluation_enabled,'authority',p.authority) order by r.grade,p.route_code),'[]') from nimena_v3_config.institutional_policy p join nimena_v3_config.route_profiles r on r.rule_version=p.rule_version and r.route_code=p.route_code),
 'cm3_methods',(select count(*) from nimena_v3_config.cm3_methods where enabled),'cm3_evaluation_methods',(select count(*) from nimena_v3_config.cm3_methods where evaluation_enabled),
 'catalogue_entries',(select count(*) from nimena_v3_config.monetary_catalogue),
 'active_tariffs',(select count(*) from nimena_v3_config.monetary_catalogue where enabled and actual_commencement_on<=current_date),
 'applicant_registration',(select coalesce(bool_or(enabled),false) from nimena_v3_config.registration_policy),
 'activated_invites',(select count(*) from nimena_v3_config.account_invitations where consumed_at is not null),
 'approved_templates',(select count(*) from nimena_v2.certificate_templates where approved_at is not null and approved_by is not null and logo_digest is not null and accent_hex is not null and signature_green_hex is not null and font_manifest is not null),
 'template_grades',(select count(distinct grade) from nimena_v2.certificate_templates where approved_at is not null and approved_by is not null and logo_digest is not null and accent_hex is not null and signature_green_hex is not null and font_manifest is not null),
 'scan_pending',(select count(*) from nimena_v3_config.evidence_items where metadata?'storage_object_id' and metadata->>'scan_state' is distinct from 'clean'),
 'sandbox_verified',(select count(*) from nimena_v3_config.payment_test_attempts where state='verified' and provider_id is not null and paid_at is not null)
);
$function$;
commit;