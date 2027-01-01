-- V3 evaluation only: preserve V2 and official approval gates.
begin;
create table nimena_v3_config.evaluation_certificate_templates(
 id uuid primary key default gen_random_uuid(),
 grade text not null check(grade in ('student','graduate','associate','corporate','fellow','honorary')),
 version integer not null check(version>0),
 wording text not null,
 renderer text not null check(renderer='watermarked-specimen-v1'),
 enabled boolean not null default true,
 unique(grade,version)
);
alter table nimena_v3_config.evaluation_certificate_templates enable row level security;
revoke all on nimena_v3_config.evaluation_certificate_templates from public,anon,authenticated,service_role;
insert into nimena_v3_config.evaluation_certificate_templates(grade,version,wording,renderer)
select grade,1,'Evaluation specimen — '||initcap(grade)||'. Not an official membership credential.','watermarked-specimen-v1'
from unnest(array['student','graduate','associate','corporate','fellow','honorary']) grade;
alter table nimena_v3_config.test_certificate_drafts alter column template_id drop not null,
 add column evaluation_template_id uuid references nimena_v3_config.evaluation_certificate_templates(id),
 add constraint v3_exact_template_source check ((template_id is null)<>(evaluation_template_id is null));
CREATE OR REPLACE FUNCTION nimena_v3_config.test_certificate_current(p_draft uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
select exists(select 1 from nimena_v3_config.test_certificate_drafts z
 join nimena_v3_config.intake_cases c on c.id=z.case_id and c.revision=z.case_revision
 left join nimena_v2.certificate_templates t on t.id=z.template_id
 left join nimena_v3_config.evaluation_certificate_templates et on et.id=z.evaluation_template_id
 cross join lateral (select nimena_v3_config.test_certificate_register(c.id) as r) v
 where z.id=p_draft and z.state in ('awaiting_render','endorsed_test') and v.r->>'current'='true'
 and coalesce(z.register_id,z.honorary_register_id)::text=v.r->>'id'
 and z.register_snapshot->>'name'=v.r->>'name' and z.register_snapshot->>'grade'=v.r->>'grade'
 and z.register_snapshot->>'membership_number'=v.r->>'number' and z.register_snapshot->>'effective_date'=v.r->>'effective_date' and z.register_snapshot->>'list_id'=v.r->>'list_id'
 and ((nimena_v3_config.certificate_template_ready(t.id,c.grade)
 and z.template_snapshot=jsonb_build_object('id',t.id,'version',t.version,'wording',t.wording,'approval_reference',t.approval_reference,'logo_digest',t.logo_digest,'accent_hex',t.accent_hex,'signature_green_hex',t.signature_green_hex,'font_manifest',t.font_manifest))
 or (et.enabled and et.grade=c.grade and z.register_snapshot->>'test_only'='true'
 and z.template_snapshot=jsonb_build_object('id',et.id,'version',et.version,'wording',et.wording,'renderer',et.renderer,'evaluation_only',true))));
$function$;
CREATE OR REPLACE FUNCTION nimena_v3_config.certificate_dispatch(op text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid();office_name text:=p->>'office';c nimena_v3_config.intake_cases%rowtype;r jsonb;t nimena_v2.certificate_templates%rowtype;et nimena_v3_config.evaluation_certificate_templates%rowtype;ts jsonb;z nimena_v3_config.test_certificate_drafts%rowtype;eid uuid;why text;v int;rid uuid;
begin
 if op not in ('certificate_queue','certificate_detail','certificate_prepare','certificate_return') then return nimena_v3_config.post_approval_dispatch(op,p);end if;
 if auth.jwt()->>'aal' is distinct from 'aal2' or coalesce(office_name,'') not in ('secretariat','national_chair') or not nimena_v3_config.office_current(u,office_name) then raise exception 'Current assigned certificate office MFA required';end if;
 if op='certificate_queue' then
 return coalesce((select jsonb_agg(jsonb_build_object('case_id',q.id,'revision',q.revision,'name',k.r->>'name','grade',q.grade,'number',k.r->>'number','current',(k.r->>'current')::boolean,'draft_count',(select count(*) from nimena_v3_config.test_certificate_drafts x where x.case_id=q.id)) order by q.created_at desc)
 from nimena_v3_config.intake_cases q cross join lateral (select nimena_v3_config.test_certificate_register(q.id) as r) k
 where k.r is not null and nimena_v3_config.test_certificate_actor(q.id,u,office_name)),'[]');end if;
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if not found or not nimena_v3_config.test_certificate_actor(c.id,u,office_name) then raise exception 'Assigned certificate case required';end if;
 r:=nimena_v3_config.test_certificate_register(c.id);if r is null then raise exception 'Test register unavailable';end if;rid:=(r->>'id')::uuid;
 if op='certificate_detail' then
 return jsonb_build_object('case_id',c.id,'revision',c.revision,'office',office_name,'name',r->>'name','grade',c.grade,'number',r->>'number','effective_date',r->>'effective_date',
 'current',(r->>'current')::boolean,'signing_enabled',false,'release_enabled',false,
 'templates',(select coalesce(jsonb_agg(item order by version desc),'[]') from (
 select x.version,jsonb_build_object('id',x.id,'version',x.version,'wording',x.wording,'approved',x.approved_at is not null,'ready',nimena_v3_config.certificate_template_ready(x.id,c.grade),'evaluation_only',false) item from nimena_v2.certificate_templates x where x.grade=c.grade
 union all select e.version,jsonb_build_object('id',e.id,'version',e.version,'wording',e.wording,'approved',false,'ready',e.enabled,'evaluation_only',true) from nimena_v3_config.evaluation_certificate_templates e where e.grade=c.grade) templates),
 'drafts',(select coalesce(jsonb_agg((to_jsonb(x)-'prepared_by')||jsonb_build_object('artifact',case when a.draft_id is null then null else jsonb_build_object('sha256',a.sha256,'rendered_at',a.rendered_at,'endorsed_at',a.endorsed_at,'key_id',a.key_id,'current',nimena_v3_config.test_certificate_current(x.id)) end) order by x.version desc),'[]') from nimena_v3_config.test_certificate_drafts x left join nimena_v3_config.test_certificate_artifacts a on a.draft_id=x.id where x.case_id=c.id),
 'events',(select coalesce(jsonb_agg(jsonb_build_object('draft_id',e.draft_id,'action',e.action,'reason',e.reason,'recorded_at',e.recorded_at) order by e.recorded_at),'[]') from nimena_v3_config.test_certificate_events e join nimena_v3_config.test_certificate_drafts x on x.id=e.draft_id where x.case_id=c.id));
 end if;
 if (p->>'revision')::int is distinct from c.revision or p->>'conflict_free' is distinct from 'yes' then raise exception 'Stale revision or conflict';end if;
 why:=btrim(coalesce(p->>'reason',''));if length(why) not between 3 and 2000 then raise exception 'Reason required';end if;
 if op='certificate_prepare' then
 if office_name<>'secretariat' or r->>'current' is distinct from 'true' then raise exception 'Current register required';end if;
 if exists(select 1 from nimena_v3_config.test_certificate_drafts x where x.case_id=c.id and x.state in ('awaiting_render','endorsed_test')) then raise exception 'Return or supersede the existing exact version first';end if;
 select * into et from nimena_v3_config.evaluation_certificate_templates where id=(p->>'template_id')::uuid and grade=c.grade and enabled for share;
 if found then
 ts:=jsonb_build_object('id',et.id,'version',et.version,'wording',et.wording,'renderer',et.renderer,'evaluation_only',true);
 else
 if not nimena_v3_config.certificate_template_ready((p->>'template_id')::uuid,c.grade) then raise exception 'Current approved or evaluation template required';end if;
 select * into t from nimena_v2.certificate_templates where id=(p->>'template_id')::uuid for share;
 ts:=jsonb_build_object('id',t.id,'version',t.version,'wording',t.wording,'approval_reference',t.approval_reference,'logo_digest',t.logo_digest,'accent_hex',t.accent_hex,'signature_green_hex',t.signature_green_hex,'font_manifest',t.font_manifest);
 end if;
 select coalesce(max(x.version),0)+1 into v from nimena_v3_config.test_certificate_drafts x where x.register_id=rid or x.honorary_register_id=rid;
 insert into nimena_v3_config.test_certificate_drafts(register_id,honorary_register_id,case_id,case_revision,version,template_id,evaluation_template_id,template_snapshot,register_snapshot,prepared_by)
 values(case when c.grade<>'honorary' then rid end,case when c.grade='honorary' then rid end,c.id,c.revision,v,t.id,et.id,ts,
 jsonb_build_object('register_id',rid,'name',r->>'name','grade',c.grade,'membership_number',r->>'number','effective_date',r->>'effective_date','list_id',r->>'list_id','test_only',true),u) returning id into eid;
 insert into nimena_v3_config.test_certificate_events(draft_id,actor_id,action,reason) values(eid,u,'prepared',why);
 else
 if office_name<>'national_chair' then raise exception 'National Chairman certificate queue required';end if;
 select * into z from nimena_v3_config.test_certificate_drafts where id=(p->>'draft_id')::uuid and case_id=c.id and state in ('awaiting_render','endorsed_test') for update;
 if not found or z.prepared_by=u or (p->>'version')::int is distinct from z.version then raise exception 'Exact independent draft review required';end if;
 update nimena_v3_config.test_certificate_drafts set state=case when z.state='endorsed_test' then 'superseded' else 'returned' end where id=z.id;
 eid:=z.id;insert into nimena_v3_config.test_certificate_events(draft_id,actor_id,action,reason) values(eid,u,case when z.state='endorsed_test' then 'superseded' else 'returned' end,why);
 end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,eid);
 return jsonb_build_object('id',eid,'signing_enabled',false,'release_enabled',false);
end$function$;
CREATE OR REPLACE FUNCTION nimena_v3_config.phase3(op text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=auth.uid(); ar text; c nimena_v3_config.intake_cases%rowtype; e nimena_v3_config.evidence_items%rowtype; v nimena_v3_config.evidence_findings%rowtype; r jsonb; cid uuid; rid uuid; own boolean; assigned boolean; mandatory boolean; k text; body_name text; details jsonb;
begin
 select a.role into ar from nimena_v3_config.actors a join auth.users au on au.id=a.user_id where a.user_id=u and a.enabled and au.email_confirmed_at is not null and not coalesce(au.is_anonymous,false) and (au.banned_until is null or au.banned_until<now());
 if ar is null then raise exception 'Isolated actor required' using errcode='42501';end if;
 if op='catalog' then
 r:=nimena_v3_config.dispatch(op,p);
 if ar='reviewer' then r:=jsonb_set(r,'{cases}',coalesce((select jsonb_agg(x) from jsonb_array_elements(r->'cases') x join nimena_v3_config.form_profiles f on f.rule_version=x->>'rule_version' and f.grade=x->>'grade' join nimena_v3_config.reviewer_offices o on o.user_id=u and o.enabled and o.body=f.review_body),'[]'::jsonb));end if;
 return r;
 end if;
 if op in ('create','respond') then return nimena_v3_config.dispatch(op,p);end if;
 cid:=(p->>'case_id')::uuid;
 select * into c from nimena_v3_config.intake_cases where id=cid for update;
 if not found then raise exception 'Case unavailable';end if;
 select review_body into body_name from nimena_v3_config.form_profiles where rule_version=c.rule_version and grade=c.grade;
 own:=c.owner_id=u;
 assigned:=ar='reviewer' and auth.jwt()->>'aal'='aal2' and exists(select 1 from nimena_v3_config.reviewer_assignments a join nimena_v3_config.reviewer_offices o on o.user_id=a.reviewer_id and o.enabled and o.body=body_name where a.case_id=cid and a.reviewer_id=u and a.enabled);
 if not(own or coalesce(assigned,false)) then raise exception 'Case unavailable' using errcode='42501';end if;
 if op='detail' then
 r:=nimena_v3_config.dispatch(op,p);
 if not own then r:=jsonb_set(r,'{case,payload}',coalesce(r#>'{case,payload}','{}'::jsonb)-array['benefactor_first','benefactor_surname','benefactor_email','benefactor_phone','benefactor_relationship','benefactor_organisation','benefactor_amount','benefactor_consent']);end if;
 return r||jsonb_build_object('evidence',(select coalesce(jsonb_agg(to_jsonb(i)||jsonb_build_object('findings',(select coalesce(jsonb_agg(to_jsonb(f) order by f.recorded_at desc,f.id),'[]'::jsonb) from nimena_v3_config.evidence_findings f where f.evidence_id=i.id)) order by i.created_at desc),'[]'::jsonb) from nimena_v3_config.evidence_items i where i.case_id=cid),'professional',(select coalesce(jsonb_agg(to_jsonb(f) order by f.recorded_at desc,f.id),'[]'::jsonb) from nimena_v3_config.professional_findings f where f.case_id=cid),'domains',(select jsonb_agg(to_jsonb(d) order by d.code) from nimena_v3_config.competence_domains d),'portfolio',(select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from nimena_v3_config.portfolio_examples x where x.case_id=cid),'tariffs',(select jsonb_agg(to_jsonb(t) order by t.charge_code) from nimena_v3_config.monetary_catalogue t where t.rule_version=c.rule_version and (t.basis=c.grade and (t.charge_code like 'A%' or t.charge_code like 'B%') or (c.grade='corporate' and t.basis in ('graduate_to_corporate','associate_to_corporate','retired_corporate','overseas_corporate')) or (c.grade='fellow' and t.basis in ('corporate_to_fellow','retired_fellow','overseas_fellow')))),'delivery',case when own then (select coalesce(jsonb_agg(to_jsonb(m)),'[]'::jsonb) from nimena_v3_config.invitation_delivery m join nimena_v3_config.benefactor_requests b on b.id=m.request_id where b.case_id=cid) else '[]'::jsonb end);
 end if;
 if (p->>'revision')::int is distinct from c.revision then raise exception 'Stale revision';end if;
 if op='request_benefactor' and c.payload->>'intake_ui'='3' then
  if not own or c.state<>'test_ready' or c.payload->>'funding_preference' not in ('individual','organisation') or lower(btrim(p->>'email')) is distinct from lower(btrim(c.payload->>'benefactor_email')) or p->>'purpose' is distinct from c.payload->>'benefactor_purpose' or (p->>'limit_kobo')::numeric is distinct from (c.payload->>'benefactor_amount')::numeric*100 or c.payload->>'benefactor_consent' is distinct from 'yes' then raise exception 'Request must match validated benefactor details';end if;
 end if;
 if op='evidence_add' then
 if not own or ar not in ('applicant','nominator') or c.state<>'test_ready' then raise exception 'Lock test intake first';end if;
 if not exists(select 1 from nimena_v3_config.route_fields f where f.rule_version=c.rule_version and f.route_code=c.route_code and f.field_key=p->>'criterion') then raise exception 'Invalid criterion';end if;
 foreach k in array array['reference','issuer','source_dates','provenance','related_record','original_filename','classification'] loop if coalesce(btrim(p->>k),'')='' or length(p->>k)>4000 then raise exception 'Missing evidence metadata';end if;end loop;
 if p->>'classification' not in ('restricted','confidential') then raise exception 'Classification';end if;
 details:=jsonb_build_object('reference',p->>'reference','issuer',p->>'issuer','source_dates',p->>'source_dates','provenance',p->>'provenance','related_record',p->>'related_record','original_filename',p->>'original_filename','classification',p->>'classification');
 select i.id into rid from nimena_v3_config.evidence_items i where i.case_id=cid and i.case_revision=c.revision and i.criterion=p->>'criterion' and i.metadata=details and i.created_by=u limit 1;
 if found then return jsonb_build_object('id',rid,'case',to_jsonb(c));end if;
 if (select count(*) from nimena_v3_config.evidence_items i where i.case_id=cid and i.case_revision=c.revision and not(i.metadata?'storage_object_id'))>=100 then raise exception 'Reference limit reached for this revision';end if;
 insert into nimena_v3_config.evidence_items(case_id,case_revision,criterion,metadata,created_by) values(cid,c.revision,p->>'criterion',details,u) returning id into rid;
 elsif op='portfolio_add' then
 if not own or c.state<>'test_ready' or c.grade not in ('corporate','fellow') then raise exception 'Portfolio unavailable';end if;
 details:='{}';
 foreach k in array array['context','own_role','issue','options','judgement','outcome','safety_ethics','learning','evidence','domains'] loop if coalesce(btrim(p->>k),'')='' or length(p->>k)>4000 then raise exception 'Missing portfolio field';end if;details:=details||jsonb_build_object(k,p->>k);end loop;
 insert into nimena_v3_config.portfolio_examples(case_id,case_revision,content,created_by) values(cid,c.revision,details,u) returning id into rid;
 elsif op in ('evidence_review','professional_finding') then
 if not coalesce(assigned,false) or own or c.state<>'test_ready' or p->>'conflict_free' is distinct from 'yes' then raise exception 'Independent assigned reviewer MFA required';end if;
 select * into e from nimena_v3_config.evidence_items where id=(p->>'evidence_id')::uuid and case_id=cid and case_revision=c.revision;
 if not found then raise exception 'Evidence does not match this revision';end if;
 foreach k in array array['method','reason'] loop if coalesce(btrim(p->>k),'')='' or length(p->>k)>4000 then raise exception 'Method and reason required';end if;end loop;
 if op='evidence_review' then
 details:=jsonb_build_object('method',p->>'method','reason',p->>'reason');
 foreach k in array array['authenticity','validity','level_relevance','acceptance'] loop if coalesce(btrim(p->>k),'')='' or length(p->>k)>4000 then raise exception 'Separate evidence findings required';end if;details:=details||jsonb_build_object(k,p->>k);end loop;
 insert into nimena_v3_config.evidence_findings(evidence_id,reviewer_id,status,details) values(e.id,u,p->>'status',details) returning id into rid;
 else
 select f.required into mandatory from nimena_v3_config.route_fields f where f.rule_version=c.rule_version and f.route_code=c.route_code and f.field_key=p->>'criterion';
 if not found then if c.grade<>'corporate' or not exists(select 1 from nimena_v3_config.competence_domains where code=p->>'criterion') then raise exception 'Invalid criterion';end if;mandatory:=c.route_code='CM3';
 elsif e.criterion<>p->>'criterion' then
 if p->>'link_confirmed' is distinct from 'yes' or not exists(select 1 from nimena_v3_config.institutional_policy pol
 where pol.rule_version=c.rule_version and pol.route_code=c.route_code and (pol.enabled or pol.evaluation_enabled)
 and p->>'criterion'=any(pol.professional_criteria)
 and (e.criterion=any(pol.evidence_criteria) or e.criterion=any(pol.professional_criteria)))
 then raise exception 'Evidence criterion mismatch: record an explicit relevant policy-linked source';end if;
 end if;
 if p->>'finding'='NA' and (mandatory or (c.route_code='GM2' and p->>'criterion' in ('training','service'))) then raise exception 'Mandatory or alternative criterion cannot be hidden';end if;
 select * into v from nimena_v3_config.evidence_findings where evidence_id=e.id order by recorded_at desc,id desc limit 1;
 if p->>'finding'='M' and (v.id is null or v.status<>'verified_accepted') then raise exception 'Accepted evidence required for Met';end if;
 insert into nimena_v3_config.professional_findings(case_id,case_revision,criterion,evidence_id,verification_id,finding,method,reason,reviewer_id) values(cid,c.revision,p->>'criterion',e.id,v.id,p->>'finding',p->>'method',p->>'reason',u) returning id into rid;
 end if;
 else return nimena_v3_config.dispatch(op,p);end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,rid);return jsonb_build_object('id',rid,'case',to_jsonb(c));
end$function$;
CREATE OR REPLACE FUNCTION nimena_v3_config.payment_test_record(p_reference text, p_provider_id text, p_amount bigint, p_currency text, p_domain text, p_status text, p_email text, p_paid_at timestamp with time zone)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a nimena_v3_config.payment_test_attempts%rowtype; c nimena_v3_config.intake_cases%rowtype;
begin
 if p_domain is distinct from 'test' or p_status is null or p_status not in ('success','reversed','failed','abandoned') or p_provider_id is null or p_provider_id!~'^[0-9]+$' then return false;end if;
 select * into a from nimena_v3_config.payment_test_attempts where reference=p_reference;if not found then return false;end if;
 select * into c from nimena_v3_config.intake_cases where id=a.case_id for update;
 select * into a from nimena_v3_config.payment_test_attempts where reference=p_reference for update;
 if p_amount is distinct from a.amount_minor or p_currency is distinct from a.currency or lower(p_email) is distinct from a.payer_email or (a.provider_id is not null and a.provider_id<>p_provider_id) then return false;end if;
 if p_status='success' and (p_paid_at is null or a.state in ('failed','abandoned','reversed')) then return false;end if;
 if a.state='verified' and p_status not in ('success','reversed') then return false;end if;
 -- Repeated signed webhook/callback verification is idempotent, including audit history.
 if a.provider_id=p_provider_id and a.state=(case when p_status='success' then 'verified' else p_status end) then return true;end if;
 -- Never turn a reversed payment back into failed/abandoned or settled.
 if a.state='reversed' then return false;end if;
 update nimena_v3_config.payment_test_attempts set provider_id=p_provider_id,state=case when p_status='success' then 'verified' else p_status end,paid_at=coalesce(paid_at,p_paid_at),updated_at=now() where reference=p_reference;
 -- Test payment is retained independently from the live initial-payment clearance table.
 if a.payer_id is not null then
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(a.payer_id,'payment_test_'||p_status,a.case_id);
 else
 insert into nimena_v3_config.guest_payment_events(request_id,reference,event) values(a.guest_request_id,a.reference,p_status);
 end if;
 return true;
end$function$;
commit;
