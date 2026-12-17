-- 034: proposed mappings, not approval. Preserve active policies and live fees.
begin;
insert into nimena_v3_config.institutional_policy(rule_version,route_code,authority,evidence_criteria,professional_criteria,enabled) values
('AGM-2026-12-12-v1','ST1','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['enrolment']::text[],array['programme','institution','level','status','dates']::text[],false),
('AGM-2026-12-12-v1','ST2','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['training']::text[],array['programme','institution','level','status','dates']::text[],false),
('AGM-2026-12-12-v1','ST3','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['placement']::text[],array['organisation','dates','duties','supervisor']::text[],false),
('AGM-2026-12-12-v1','GM1','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['qualification']::text[],array['award','discipline','institution','completion','development']::text[],false),
('AGM-2026-12-12-v1','GM2','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['coc_evidence']::text[],array['coc','issuer','validity','anchor','duties']::text[],false),
('AGM-2026-12-12-v1','GM3','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['qualification','practice_evidence']::text[],array['award','institution','completion','practice','employer','duties','supervisor']::text[],false),
('AGM-2026-12-12-v1','AM1','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['qualification','practice_evidence']::text[],array['award','practice','duties','relevance']::text[],false),
('AGM-2026-12-12-v1','AM2','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['qualification','practice_evidence']::text[],array['award','practice','duties','relevance']::text[],false),
('AGM-2026-12-12-v1','AM3','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['references']::text[],array['equivalence','practice','projects','relevance']::text[],false),
('AGM-2026-12-12-v1','CM1','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['standing_evidence','practice_evidence']::text[],array['institution','designation','number','standing','engagement','ethics','cpd','D1','D2','D3','D4','D5','D6']::text[],false),
('AGM-2026-12-12-v1','CM2','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['qualification','practice_evidence']::text[],array['award','completion','practice','study','ethics','cpd','D1','D2','D3','D4','D5','D6']::text[],false),
('AGM-2026-12-12-v1','CM3','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['coc_evidence','service_evidence','training_evidence']::text[],array['coc','issuer','anchor','service','safety','portfolio','ethics','cpd','D1','D2','D3','D4','D5','D6']::text[],false),
('AGM-2026-12-12-v1','CM4','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['qualification','practice_evidence']::text[],array['award','practice','duties','relevance','projects','ethics','cpd','D1','D2','D3','D4','D5','D6']::text[],false),
('AGM-2026-12-12-v1','CM5','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['standing_evidence','practice_evidence']::text[],array['institution','designation','registration','recognition','practice','ethics','cpd','D1','D2','D3','D4','D5','D6']::text[],false),
('AGM-2026-12-12-v1','F1','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['standing_evidence','experience_evidence']::text[],array['member_number','history','experience','qualifications','leadership','publications','agm','contribution']::text[],false),
('AGM-2026-12-12-v1','council','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['evidence']::text[],array['nominee','nonmembership','motion','resolution','grounds','integrity']::text[],false),
('AGM-2026-12-12-v1','individual','Draft implementation mapping from supplied Schedule 3 and Addendum; pending responsible review-body and Secretariat acceptance',array['evidence']::text[],array['nominee','nonmembership','grounds','integrity']::text[],false)
on conflict(rule_version,route_code) do nothing;
insert into nimena_v3_config.cm3_methods(rule_version,method_code,authority_reference,description,second_checker_required,enabled)
values('AGM-2026-12-12-v1','MANUAL-VERIFIED-MONTHS-DRAFT','Addendum 8.3–8.5: Membership Committee accepted method still required','Reviewer-calculated numeric eligible months from verified accepted non-overlapping post-watchkeeper intervals. Retain working and source evidence; exclude ineligible intervals and ensure responsible sea months are a subset. No automated date-to-month conversion. The exact month convention must be supplied and accepted.',true,false)
on conflict(rule_version,method_code) do nothing;
create function nimena_v3_config.release_readiness() returns jsonb language sql stable set search_path='' as $$
select jsonb_build_object(
 'routes',(select count(*) from nimena_v3_config.route_profiles),
 'policies_prepared',(select count(*) from nimena_v3_config.institutional_policy),
 'policies_enabled',(select count(*) from nimena_v3_config.institutional_policy where enabled),
 'policy_rows',(select coalesce(jsonb_agg(jsonb_build_object('route',p.route_code,'grade',r.grade,'evidence',p.evidence_criteria,'professional',p.professional_criteria,'accepted',p.enabled,'authority',p.authority) order by r.grade,p.route_code),'[]') from nimena_v3_config.institutional_policy p join nimena_v3_config.route_profiles r on r.rule_version=p.rule_version and r.route_code=p.route_code),
 'cm3_methods',(select count(*) from nimena_v3_config.cm3_methods where enabled),
 'catalogue_entries',(select count(*) from nimena_v3_config.monetary_catalogue),
 'active_tariffs',(select count(*) from nimena_v3_config.monetary_catalogue where enabled and actual_commencement_on<=current_date),
 'applicant_registration',(select coalesce(bool_or(enabled),false) from nimena_v3_config.registration_policy),
 'activated_invites',(select count(*) from nimena_v3_config.account_invitations where consumed_at is not null),
 'approved_templates',(select count(*) from nimena_v2.certificate_templates where approved_at is not null and approved_by is not null and logo_digest is not null and accent_hex is not null and signature_green_hex is not null and font_manifest is not null),
 'template_grades',(select count(distinct grade) from nimena_v2.certificate_templates where approved_at is not null and approved_by is not null and logo_digest is not null and accent_hex is not null and signature_green_hex is not null and font_manifest is not null),
 'scan_pending',(select count(*) from nimena_v3_config.evidence_items where metadata?'storage_object_id' and metadata->>'scan_state' is distinct from 'clean'),
 'sandbox_verified',(select count(*) from nimena_v3_config.payment_test_attempts where state='verified' and provider_id is not null and paid_at is not null)
);
$$;
revoke all on function nimena_v3_config.release_readiness() from public,anon,authenticated,service_role;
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
 if actor_role in ('admin','auditor','officer','reviewer') and exists(select 1 from nimena_v3_config.controlled_test_offices o where o.user_id=u) and not exists(select 1 from nimena_v3_config.controlled_test_offices o where o.user_id=u and o.revoked_at is null and o.ends_at>now()) then raise exception 'Controlled test appointment expired or revoked' using errcode='42501';end if;
 if op='release_readiness' then
 if auth.jwt()->>'aal' is distinct from 'aal2' or not (nimena_v3_config.admin_access(u,'admin') or nimena_v3_config.admin_access(u,'auditor')) then raise exception 'Administrative access required' using errcode='42501';end if;
 return nimena_v3_config.release_readiness();
 end if;
 return nimena_v3_config.invitation_dispatch(op,p);
end$function$

;
commit;