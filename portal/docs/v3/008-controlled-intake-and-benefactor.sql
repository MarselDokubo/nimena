-- V3-only intake UX additions; existing cases and snapshots remain unchanged.
CREATE OR REPLACE FUNCTION nimena_v3_config.validate_intake(p_route text, p_payload jsonb, p_complete boolean)
 RETURNS text[]
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare errors text[]:='{}'; k text; f record; structured boolean; expected_name text; actor_email text; birth date;
begin
 if p_payload is null or jsonb_typeof(p_payload)<>'object' or octet_length(p_payload::text)>100000 then return array['Invalid payload']; end if;
 if not exists(select 1 from nimena_v3_config.route_fields where rule_version='AGM-2026-12-12-v1' and route_code=p_route) then return array['Unknown route']; end if;
 for k in select jsonb_object_keys(p_payload) loop
 if k not in ('name','contact','declaration','first_name','surname','other_names','title','birth_date','sex','country_origin','country_residence','address','city','state_province','phone','email','name_order','name_confirmed','identity_schema','funding_preference','intake_ui','study_year','benefactor_first','benefactor_surname','benefactor_email','benefactor_phone','benefactor_relationship','benefactor_organisation','benefactor_purpose','benefactor_amount','benefactor_consent') and not exists(select 1 from nimena_v3_config.route_fields where rule_version='AGM-2026-12-12-v1' and route_code=p_route and field_key=k) then errors:=array_append(errors,'Unexpected field: '||k);
 elsif jsonb_typeof(p_payload->k)<>'string' or length(p_payload->>k)>8000 then errors:=array_append(errors,'Invalid field: '||k); end if;
 end loop;
 structured:=p_route not in ('individual','council');
 if structured and (p_complete or p_payload?'identity_schema') then
 if p_payload->>'identity_schema' is distinct from '2' then errors:=array_append(errors,'Structured personal details required');end if;
 foreach k in array array['first_name','surname','other_names','title','country_origin','country_residence','city','state_province'] loop
 if length(coalesce(p_payload->>k,''))>150 then errors:=array_append(errors,'Personal field too long: '||k);end if;
 end loop;
 if length(coalesce(p_payload->>'address',''))>500 then errors:=array_append(errors,'Address too long');end if;
 if coalesce(p_payload->>'name_order','') not in ('first','surname') then errors:=array_append(errors,'Select certificate name arrangement');end if;
 expected_name:=case when p_payload->>'name_order'='surname' then concat_ws(' ',nullif(btrim(p_payload->>'surname'),''),nullif(btrim(p_payload->>'first_name'),''),nullif(btrim(p_payload->>'other_names'),'')) else concat_ws(' ',nullif(btrim(p_payload->>'first_name'),''),nullif(btrim(p_payload->>'other_names'),''),nullif(btrim(p_payload->>'surname'),'')) end;
 if coalesce(btrim(p_payload->>'first_name'),'')<>'' and coalesce(btrim(p_payload->>'surname'),'')<>'' and p_payload->>'name' is distinct from expected_name then errors:=array_append(errors,'Certificate name does not match name components');end if;
 if coalesce(p_payload->>'phone','')<>'' and (p_payload->>'phone' !~ '^[+0-9() .-]{7,30}$' or length(regexp_replace(p_payload->>'phone','[^0-9]','','g')) not between 7 and 15 or p_payload->>'contact' is distinct from p_payload->>'phone') then errors:=array_append(errors,'Invalid telephone number');end if;
 if coalesce(p_payload->>'birth_date','')<>'' then
 begin
 if p_payload->>'birth_date' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'date';end if;
 birth:=(p_payload->>'birth_date')::date;
 if birth>current_date or birth<date '1900-01-01' then errors:=array_append(errors,'Invalid date of birth');end if;
 exception when others then errors:=array_append(errors,'Invalid date of birth');end;
 end if;
 select lower(email) into actor_email from auth.users where id=auth.uid();
 if actor_email is null or lower(p_payload->>'email') is distinct from actor_email then errors:=array_append(errors,'Registered account email required');end if;
 if coalesce(p_payload->>'funding_preference','') not in ('self','individual','organisation') then errors:=array_append(errors,'Select funding preference');end if;
 if p_complete then
 foreach k in array array['first_name','surname','phone'] loop if coalesce(btrim(p_payload->>k),'')='' then errors:=array_append(errors,'Missing: '||k);end if;end loop;
 if p_payload->>'name_confirmed' is distinct from 'yes' then errors:=array_append(errors,'Confirm certificate name');end if;
 end if;
 end if;
 if structured and p_complete and p_payload->>'intake_ui' is distinct from '3' then errors:=array_append(errors,'Open the updated intake before validation');end if;
 if p_payload->>'intake_ui'='3' then
 if p_route in ('ST1','ST2','ST3') and p_complete then
  begin
   if coalesce(p_payload->>'dates','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2} / [0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Invalid date range';end if;
   if split_part(p_payload->>'dates',' / ',1)::date>split_part(p_payload->>'dates',' / ',2)::date then raise exception 'Invalid date range';end if;
  exception when others then errors:=array_append(errors,'Select valid programme or placement dates in chronological order');end;
 end if;
 if p_complete and p_route='ST1' and coalesce(p_payload->>'status','') not in ('Admitted — awaiting commencement','Currently enrolled','Temporarily deferred','Completed — awaiting result','Completed — awaiting graduation','Graduated') then errors:=array_append(errors,'Select a standard enrolment status');end if;
 if p_complete and p_route='ST2' and coalesce(p_payload->>'status','') not in ('Accepted — awaiting commencement','Currently in training','Temporarily deferred','Completed — awaiting confirmation','Completed') then errors:=array_append(errors,'Select a standard training status');end if;
 if p_complete and p_route='GM1' and coalesce(p_payload->>'development','') not in ('Employed','Self-employed','Graduate trainee','Seeking employment','Further study','Other') then errors:=array_append(errors,'Select employment/development status');end if;
 if p_payload->>'funding_preference' in ('individual','organisation') then
  foreach k in array array['benefactor_first','benefactor_surname','benefactor_email','benefactor_phone','benefactor_relationship','benefactor_organisation','benefactor_amount'] loop
   if length(coalesce(p_payload->>k,''))>254 then errors:=array_append(errors,'Benefactor field too long: '||k);end if;
  end loop;
  if p_complete then
   foreach k in array array['benefactor_first','benefactor_surname','benefactor_email','benefactor_phone','benefactor_relationship','benefactor_purpose','benefactor_amount'] loop
    if coalesce(btrim(p_payload->>k),'')='' then errors:=array_append(errors,'Missing: '||k);end if;
   end loop;
   if p_payload->>'funding_preference'='organisation' and coalesce(btrim(p_payload->>'benefactor_organisation'),'')='' then errors:=array_append(errors,'Organisation name required');end if;
   if lower(btrim(p_payload->>'benefactor_email'))=actor_email or coalesce(p_payload->>'benefactor_email','') !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then errors:=array_append(errors,'Independent benefactor email required');end if;
   if coalesce(p_payload->>'benefactor_phone','') !~ '^[+0-9() .-]{7,30}$' or length(regexp_replace(coalesce(p_payload->>'benefactor_phone',''),'[^0-9]','','g')) not between 7 and 15 then errors:=array_append(errors,'Valid benefactor telephone required');end if;
   if coalesce(p_payload->>'benefactor_relationship','') not in ('Parent / guardian','Relative','Friend','Mentor','Employer','Educational institution','Foundation','Professional organisation','Other') then errors:=array_append(errors,'Select relationship');end if;
   if coalesce(p_payload->>'benefactor_purpose','') not in ('application','admission','subscription') then errors:=array_append(errors,'Select support purpose');end if;
   begin if coalesce(p_payload->>'benefactor_amount','') !~ '^[0-9]{1,9}(\.[0-9]{1,2})?$' or (p_payload->>'benefactor_amount')::numeric not between 0.01 and 100000000 then raise exception 'Amount';end if; exception when others then errors:=array_append(errors,'Valid maximum support amount required');end;
   if p_payload->>'benefactor_consent' is distinct from 'yes' then errors:=array_append(errors,'Benefactor contact permission required');end if;
  end if;
 end if;
 end if;
 if p_complete then
 for f in select field_key,label from nimena_v3_config.route_fields where rule_version='AGM-2026-12-12-v1' and route_code=p_route and required loop
 if coalesce(btrim(p_payload->>f.field_key),'')='' then errors:=array_append(errors,'Missing: '||f.label); end if;
 end loop;
 if coalesce(btrim(p_payload->>'name'),'')='' or coalesce(btrim(p_payload->>'contact'),'')='' then errors:=array_append(errors,'Name and contact required'); end if;
 if p_payload->>'declaration' is distinct from 'accepted' then errors:=array_append(errors,'Declaration required'); end if;
 if p_route='GM2' and coalesce(btrim(p_payload->>'training'),'')='' and coalesce(btrim(p_payload->>'service'),'')='' then errors:=array_append(errors,'Training and/or service evidence required'); end if;
 end if;
 return errors;
end $function$
;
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
 elsif e.criterion<>p->>'criterion' then raise exception 'Evidence criterion mismatch';end if;
 if p->>'finding'='NA' and (mandatory or (c.route_code='GM2' and p->>'criterion' in ('training','service'))) then raise exception 'Mandatory or alternative criterion cannot be hidden';end if;
 select * into v from nimena_v3_config.evidence_findings where evidence_id=e.id order by recorded_at desc,id desc limit 1;
 if p->>'finding'='M' and (v.id is null or v.status<>'verified_accepted') then raise exception 'Accepted evidence required for Met';end if;
 insert into nimena_v3_config.professional_findings(case_id,case_revision,criterion,evidence_id,verification_id,finding,method,reason,reviewer_id) values(cid,c.revision,p->>'criterion',e.id,v.id,p->>'finding',p->>'method',p->>'reason',u) returning id into rid;
 end if;
 else return nimena_v3_config.dispatch(op,p);end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,rid);return jsonb_build_object('id',rid,'case',to_jsonb(c));
end$function$
;
