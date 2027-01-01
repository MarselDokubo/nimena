-- Staged CM3 verification. Approved method and designation records must be configured before use.
begin;
create table nimena_v3_config.cm3_methods(
 rule_version text not null,method_code text not null check(length(btrim(method_code)) between 3 and 200),
 authority_reference text not null check(length(btrim(authority_reference)) between 3 and 2000),
 description text not null,second_checker_required boolean not null,enabled boolean not null default false,
 primary key(rule_version,method_code));
create table nimena_v3_config.cm3_signoffs(
 id uuid primary key default gen_random_uuid(),report_id uuid not null references nimena_v3_config.cm3_reports(id),
 reviewer_id uuid not null references auth.users(id),method_code text not null,method_snapshot jsonb not null,
 evidence_links jsonb not null,reason text not null,recorded_at timestamptz not null default now());
alter table nimena_v3_config.cm3_methods enable row level security;
alter table nimena_v3_config.cm3_signoffs enable row level security;
revoke all on nimena_v3_config.cm3_methods,nimena_v3_config.cm3_signoffs from public,anon,authenticated,service_role;
create function nimena_v3_config.cm3_review_authorised(p_case uuid,p_user uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.reviewer_assignments a
 join nimena_v3_config.reviewer_offices o on o.user_id=a.reviewer_id and o.body='committee' and o.enabled
 join nimena_v3_config.actors x on x.user_id=a.reviewer_id and x.role='reviewer' and x.enabled
 where a.case_id=p_case and a.reviewer_id=p_user and a.enabled and nimena_v3_config.institutional_can(p_case,p_user,'committee'));
$$;
-- Evidence must match the exact current case/revision and latest positive verification.
create function nimena_v3_config.cm3_evidence_link(p_case uuid,p_revision integer,p_evidence uuid,p_kind text) returns jsonb language sql stable set search_path='' as $$
select jsonb_build_object('evidence_id',e.id,'finding_id',v.id)
 from nimena_v3_config.evidence_items e join lateral
 (select f.id,f.status,f.details from nimena_v3_config.evidence_findings f where f.evidence_id=e.id order by f.recorded_at desc,f.id desc limit 1) v on true
 where e.id=p_evidence and e.case_id=p_case and e.case_revision=p_revision
 and (case when p_kind='anchor' then e.criterion in ('anchor','coc_evidence') else e.criterion in ('service','service_evidence') end)
 and v.status='verified_accepted' and v.details @> '{"authenticity":"confirmed","validity":"confirmed","level_relevance":"satisfied","acceptance":"accepted"}'
 and (not(e.metadata?'storage_object_id') or e.metadata->>'scan_state'='clean');
$$;
create function nimena_v3_config.cm3_signoff_current(p_case uuid) returns boolean language plpgsql stable set search_path='' as $$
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
 select * into m from nimena_v3_config.cm3_methods where rule_version=c.rule_version and method_code=s.method_code and enabled;
 if not found or to_jsonb(m) is distinct from s.method_snapshot or r.report->>'method' is distinct from m.method_code
 or (m.second_checker_required and s.reviewer_id=r.reviewer_id)
 or not nimena_v3_config.cm3_review_authorised(c.id,s.reviewer_id) or not nimena_v3_config.cm3_review_authorised(c.id,r.reviewer_id) then return false;end if;
 if jsonb_array_length(s.evidence_links)<>jsonb_array_length(r.report->'rows')+1 then return false;end if;
 for link in select value from jsonb_array_elements(s.evidence_links) loop
  if nimena_v3_config.cm3_evidence_link(c.id,c.revision,(link->>'evidence_id')::uuid,link->>'kind') is distinct from (link-'kind'-'period') then return false;end if;
 end loop;
 return true;
end$$;
create function nimena_v3_config.cm3_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
   'methods',(select coalesce(jsonb_agg(jsonb_build_object('code',method_code,'description',description,'authority',authority_reference,'second_checker_required',second_checker_required) order by method_code),'[]') from nimena_v3_config.cm3_methods where rule_version=c.rule_version and enabled),
   'report',case when r.id is not null then to_jsonb(r) else null end,
   'can_verify',r.id is not null and nimena_v3_config.cm3_review_authorised(c.id,u) and exists(select 1 from nimena_v3_config.cm3_methods x where x.rule_version=c.rule_version and x.method_code=r.report->>'method' and x.enabled and (not x.second_checker_required or r.reviewer_id<>u)),
   'anchor_options',(select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'criterion',e.criterion,'label',left(coalesce(e.metadata->>'original_filename',e.metadata->>'reference',e.id::text),150))),'[]') from nimena_v3_config.evidence_items e where e.case_id=c.id and e.case_revision=c.revision and nimena_v3_config.cm3_evidence_link(c.id,c.revision,e.id,'anchor') is not null),
   'service_options',(select coalesce(jsonb_agg(jsonb_build_object('id',e.id,'criterion',e.criterion,'label',left(coalesce(e.metadata->>'original_filename',e.metadata->>'reference',e.id::text),150))),'[]') from nimena_v3_config.evidence_items e where e.case_id=c.id and e.case_revision=c.revision and nimena_v3_config.cm3_evidence_link(c.id,c.revision,e.id,'service') is not null)));
 end if;
 if c.route_code<>'CM3' or c.state<>'test_ready' or (p->>'revision')::int is distinct from c.revision
 or auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v3_config.cm3_review_authorised(c.id,u)
 or nimena_v3_config.institutional_stage(c.id,c.revision)<>'review' or not nimena_v3_config.professional_sponsorship_clear(c.id)
 or p->>'conflict_free' is distinct from 'yes' or exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing')) then raise exception 'Assigned independent CM3 review required';end if;
 if op='cm3' then
  if not exists(select 1 from nimena_v3_config.cm3_methods x where x.rule_version=c.rule_version and x.method_code=p->'report'->>'method' and x.enabled) then raise exception 'Approved month method required';end if;
  return nimena_v3_config.lifecycle_dispatch(op,p);
 end if;
 select * into r from nimena_v3_config.cm3_reports where case_id=c.id and case_revision=c.revision order by recorded_at desc,id desc limit 1;
 if not found or r.id is distinct from (p->>'report_id')::uuid or r.calculation->>'status' is distinct from 'TIME THRESHOLDS MET' then raise exception 'Exact current passing numerical report required';end if;
 select * into m from nimena_v3_config.cm3_methods where rule_version=c.rule_version and method_code=r.report->>'method' and enabled;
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
end$$;
revoke all on function nimena_v3_config.cm3_review_authorised(uuid,uuid),nimena_v3_config.cm3_evidence_link(uuid,integer,uuid,text),nimena_v3_config.cm3_signoff_current(uuid),nimena_v3_config.cm3_dispatch(text,jsonb) from public,anon,authenticated,service_role;
create or replace function nimena_v3_config.institutional_gates(p_case uuid) returns jsonb language plpgsql stable set search_path='' as $$
declare c nimena_v3_config.intake_cases%rowtype; pol nimena_v3_config.institutional_policy%rowtype; docs boolean:=false; merits boolean:=false; finance_ok boolean;
begin
 select * into c from nimena_v3_config.intake_cases where id=p_case;if not found then return '{}'::jsonb;end if;
 select * into pol from nimena_v3_config.institutional_policy where rule_version=c.rule_version and route_code=c.route_code and enabled;
 finance_ok:=c.grade='honorary' or exists(select 1 from nimena_v3_config.initial_payment_clearances pay
 join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code=pay.charge_code and t.basis=c.grade
 where pay.case_id=c.id and pay.case_revision=c.revision and pay.revoked_at is null and t.enabled and t.actual_commencement_on<=current_date
 and t.charge_code in ('A001','A002','A003','A004','A005') and t.amount_minor=pay.amount_minor and t.currency=pay.currency);
 if pol.enabled then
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
 return jsonb_build_object('policy',coalesce(pol.enabled,false),'initial_finance',nimena_v3_config.payment_test_clear(c.id),'actual_fee_clearance',finance_ok,'evidence',docs,'professional',merits,
 'sponsorship_or_nomination',case when c.grade='honorary' then nimena_v3_config.nomination_clear(c.id) else nimena_v3_config.professional_sponsorship_clear(c.id) end,
 'cm3_independent',nimena_v3_config.cm3_signoff_current(c.id),'revision_current',c.state='test_ready' and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing')));
end$$;


CREATE OR REPLACE FUNCTION nimena_v3_config.shared_dispatch(op text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); actor_role text;
begin
 select a.role into actor_role from nimena_v3_config.actors a where a.user_id=u and a.enabled;
 if u is null or actor_role is null then raise exception 'Approved V3 test actor required' using errcode='42501';end if;
 if exists(select 1 from nimena_v3_config.dual_test_identities d where d.user_id=u) then
  if not exists(select 1 from nimena_v3_config.dual_test_identities d where d.user_id=u and d.allowed_role=actor_role)
  or not exists(select 1 from nimena_v2.test_access t where t.user_id=u and t.enabled)
  then raise exception 'Dual test authorization unavailable' using errcode='42501';end if;
 elsif exists(select 1 from public.user_roles r where r.user_id=u and r.revoked_at is null)
 or exists(select 1 from nimena_v2.test_access t where t.user_id=u)
 or exists(select 1 from nimena_v2.appointments a where a.user_id=u)
 then raise exception 'Dedicated V3 test actor required' using errcode='42501';end if;
 return nimena_v3_config.cm3_dispatch(op,p);
end$function$;
commit;
