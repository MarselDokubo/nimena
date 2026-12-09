
-- Private nomination evidence quarantine: immutable after nomination submission.
create function nimena_v2.honorary_upload_allowed(p_path text) returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); h nimena_v2.honorary_intake%rowtype;
begin
 if actor is null or auth.jwt()->>'aal' is distinct from 'aal2' or split_part(p_path,'/',1)<>actor::text or cardinality(string_to_array(p_path,'/'))<>4 or split_part(p_path,'/',3) not in ('nomination_letter','nominee_profile','contribution_evidence','council_motion') or split_part(p_path,'/',4) !~ '^[0-9a-f-]{36}_[A-Za-z0-9_-]{1,90}[.](jpg|png|pdf)$' then return false;end if;
 if not exists(select 1 from nimena_v2.test_access t join auth.users u on u.id=t.user_id where t.user_id=actor and t.enabled and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())) then return false;end if;
 select * into h from nimena_v2.honorary_intake where id::text=split_part(p_path,'/',2) and initiator_id=actor and stage='draft' for update;
 if not found or (h.pathway<>'council_led' and split_part(p_path,'/',3)='council_motion') then return false;end if;
 if not (case when h.pathway='council_led' then nimena_v2.honorary_staff(actor,'secretariat') else exists(select 1 from nimena_v2.directory d where d.user_id=actor and nimena_v2.honorary_eligible(d.person_id,false)) end) then return false;end if;
 return (select count(*) from storage.objects o where o.bucket_id='nimena-v2-evidence' and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=h.id::text)<20;
end $$;
revoke all on function nimena_v2.honorary_upload_allowed(text) from public,anon,authenticated;
grant execute on function nimena_v2.honorary_upload_allowed(text) to authenticated;
create policy v2_honorary_draft_upload on storage.objects for insert to authenticated with check(bucket_id='nimena-v2-evidence' and nimena_v2.honorary_upload_allowed(name));
create function nimena_v2.honorary_uploaded_categories(p_id uuid,p_actor uuid) returns text[] language sql stable set search_path='' as $$
 select coalesce(array_agg(distinct split_part(o.name,'/',3)),'{}'::text[]) from storage.objects o where o.bucket_id='nimena-v2-evidence' and split_part(o.name,'/',1)=p_actor::text and split_part(o.name,'/',2)=p_id::text and split_part(o.name,'/',3) in ('nomination_letter','nominee_profile','contribution_evidence','council_motion') and cardinality(string_to_array(o.name,'/'))=4 and split_part(o.name,'/',4) ~ '^[0-9a-f-]{36}_[A-Za-z0-9_-]{1,90}[.](jpg|png|pdf)$';
$$;
revoke all on function nimena_v2.honorary_uploaded_categories(uuid,uuid) from public,anon,authenticated;

CREATE OR REPLACE FUNCTION nimena_v2.honorary_action(p_action text, p_id uuid, p_version integer, p_pathway text, p_package jsonb, p_person uuid, p_attestation jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); me uuid; staff boolean; h nimena_v2.honorary_intake%rowtype; k text; clean jsonb:='{}'::jsonb; v text;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'MFA required';end if;
 select person_id into me from nimena_v2.directory where user_id=actor and nimena_v2.honorary_eligible(person_id,false);
 staff:=exists(select 1 from nimena_v2.appointments where user_id=actor and office='secretariat' and revoked_at is null and starts_at<=now() and (ends_at is null or ends_at>now()));
 if p_action in ('create','save') then
 if p_action='save' then
  select * into h from nimena_v2.honorary_intake where id=p_id for update;
  if not found or h.initiator_id<>actor or h.stage<>'draft' or h.version<>p_version then raise exception 'Current owned draft required';end if;
  p_pathway:=h.pathway;
 end if;
 if not coalesce((p_pathway='fellow_led' and me is not null) or (p_pathway='council_led' and staff),false) then raise exception 'Eligible nominator or appointed Secretariat required';end if;
 if jsonb_typeof(p_package) is distinct from 'object' or octet_length(p_package::text)>45000 then raise exception 'Invalid nomination package';end if;
 foreach k in array array['nominee_name','nominee_profile','nomination_letter','nimena_contribution','maritime_contribution','evidence_references','motion_text','motion_reference','motion_date'] loop
  v:=btrim(coalesce(p_package->>k,''));if length(v)>8000 then raise exception 'Field too long';end if;
  if p_pathway='fellow_led' and k in ('motion_text','motion_reference','motion_date') then continue;end if;
  clean:=clean||jsonb_build_object(k,v);
 end loop;
 if length(clean->>'nominee_name') not between 3 and 300 then raise exception 'Nominee name required';end if;
 if p_action='create' then
 insert into nimena_v2.honorary_intake(initiator_id,pathway,package) values(actor,p_pathway,clean) returning * into h;
 if p_pathway='fellow_led' then insert into nimena_v2.honorary_nominators(nomination_id,person_id,version) values(h.id,me,h.version);end if;
 else update nimena_v2.honorary_intake set package=clean where id=h.id;end if;
 return h.id;
 end if;
 select * into h from nimena_v2.honorary_intake where id=p_id for update;
 if not found or h.version<>p_version then raise exception 'Current nomination version required';end if;
 if p_action='invite' then
 if h.initiator_id<>actor or me is null or h.pathway<>'fellow_led' or h.stage<>'draft' or p_person=me or not nimena_v2.honorary_eligible(p_person,true) then raise exception 'Eligible distinct opt-in Fellow required';end if;
 if (select count(*) from nimena_v2.honorary_nominators where nomination_id=h.id and version=h.version)>=10 then raise exception 'Maximum ten nominators for controlled intake';end if;
 insert into nimena_v2.honorary_nominators(nomination_id,person_id,version) values(h.id,p_person,h.version) on conflict do nothing;
 elsif p_action='submit' then
 if h.initiator_id<>actor or h.stage<>'draft' or not coalesce((h.pathway='fellow_led' and me is not null) or (h.pathway='council_led' and staff),false) then raise exception 'Authorized owned draft required';end if;
 foreach k in array array['nominee_name','nominee_profile','nomination_letter','nimena_contribution','maritime_contribution','evidence_references'] loop
 if length(btrim(coalesce(h.package->>k,'')))<3 then raise exception 'Complete nomination package required';end if;end loop;
 if not (array['nomination_letter','nominee_profile','contribution_evidence'] <@ nimena_v2.honorary_uploaded_categories(h.id,actor)) or (h.pathway='council_led' and not ('council_motion'=any(nimena_v2.honorary_uploaded_categories(h.id,actor)))) then raise exception 'Required nomination documents missing';end if;
 if h.pathway='fellow_led' then
 if (select count(*) from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and nimena_v2.honorary_eligible(n.person_id,false))<2 then raise exception 'At least two current eligible nominators required';end if;
 update nimena_v2.honorary_intake set stage='endorsements_pending',submitted_at=now() where id=h.id;
 else
 foreach k in array array['motion_text','motion_reference','motion_date'] loop if length(btrim(coalesce(h.package->>k,'')))<3 then raise exception 'Council motion record required';end if;end loop;
 if (h.package->>'motion_date') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or (h.package->>'motion_date')::date>current_date then raise exception 'Valid meeting date required';end if;
 update nimena_v2.honorary_intake set stage='authority_pending',submitted_at=now() where id=h.id;
 end if;
 elsif p_action='endorse' then
 if me is null or h.pathway<>'fellow_led' or h.stage not in ('endorsements_pending','screening_pending') or not coalesce(p_attestation @> '{"reviewed_version":true,"conflict_free":true,"not_nominee":true,"supports":true}'::jsonb,false) or length(btrim(coalesce(p_attestation->>'relationship',''))) not between 3 and 2000 or length(btrim(coalesce(p_attestation->>'basis',''))) not between 3 and 2000 then raise exception 'Current assigned eligible nominator and attestation required';end if;
 update nimena_v2.honorary_nominators set endorsed_at=now(),attestation=jsonb_build_object('reviewed_version',true,'conflict_free',true,'not_nominee',true,'supports',true,'relationship',btrim(p_attestation->>'relationship'),'basis',btrim(p_attestation->>'basis')) where nomination_id=h.id and person_id=me and version=h.version and endorsed_at is null;
 if not found then raise exception 'Assigned unendorsed nomination required';end if;
 if (select count(*) from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and n.endorsed_at is not null and nimena_v2.honorary_eligible(n.person_id,false))>=2 then update nimena_v2.honorary_intake set stage='screening_pending' where id=h.id;end if;
 else raise exception 'Unsupported nomination operation';end if;
 insert into nimena_v2.operations_audit(actor_id,action,details) values(actor,'honorary_'||p_action,jsonb_build_object('nomination_id',h.id,'version',h.version,'test_only',true));
 return h.id;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.honorary_screen(p_id uuid, p_version integer, p_review jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); h nimena_v2.honorary_intake%rowtype; cid uuid; k text; clean jsonb;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v2.honorary_staff(actor,'secretariat') then raise exception 'Appointed Secretariat MFA required';end if;
 select * into h from nimena_v2.honorary_intake where id=p_id for update;
 if not found or h.version<>p_version or h.submitted_at is null or h.stage not in ('screening_pending','authority_pending') or h.shared_case_id is not null or h.initiator_id=actor or exists(select 1 from nimena_v2.honorary_nominators n join nimena_v2.directory d on d.person_id=n.person_id where n.nomination_id=h.id and n.version=h.version and d.user_id=actor) then raise exception 'Independent current nomination screening required';end if;
 if not coalesce(p_review @> '{"conflict_free":true,"nonmember_checked":true,"package_checked":true,"test_only_confirmed":true}'::jsonb,false) then raise exception 'Screening confirmations required';end if;
 foreach k in array array['register_reference','identity_reference','contribution_reference','note'] loop if length(btrim(coalesce(p_review->>k,''))) not between 3 and 2000 then raise exception 'Screening evidence references and reasons required';end if;end loop;
 if h.pathway='council_led' and (not coalesce(p_review @> '{"motion_checked":true}'::jsonb,false) or length(btrim(coalesce(p_review->>'motion_verification_reference',''))) not between 3 and 2000) then raise exception 'Independent collective Council motion check required';end if;
 if h.pathway='fellow_led' and (select count(distinct n.person_id) from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and n.endorsed_at is not null and nimena_v2.honorary_eligible(n.person_id,false) and n.attestation @> '{"reviewed_version":true,"conflict_free":true,"not_nominee":true,"supports":true}'::jsonb)<2 then raise exception 'Two current valid nomination endorsements required';end if;
 if exists(select 1 from nimena_v2.directory d where lower(btrim(d.display_name))=lower(btrim(h.package->>'nominee_name'))) then raise exception 'Potential existing member match; independent identity resolution required';end if;
 if exists(select 1 from nimena_v2.tariffs where grade='honorary' and timing='initial' and enabled) then raise exception 'Unexpected honorary initial tariff; configuration review required';end if;
 clean:=jsonb_build_object('conflict_free',true,'nonmember_checked',true,'package_checked',true,'test_only_confirmed',true,'motion_checked',coalesce(p_review @> '{"motion_checked":true}'::jsonb,false),'register_reference',btrim(p_review->>'register_reference'),'identity_reference',btrim(p_review->>'identity_reference'),'contribution_reference',btrim(p_review->>'contribution_reference'),'note',btrim(p_review->>'note'),'motion_verification_reference',case when h.pathway='council_led' then btrim(p_review->>'motion_verification_reference') else null end);
 insert into nimena_v2.cases(id,applicant_id,initiator_id,grade,route,intake,stage,version,test_only) values(h.id,null,h.initiator_id,'honorary','HF1',h.pathway,'screening',h.version,true) returning id into cid;
 insert into nimena_v2.versions(case_id,version,snapshot,submitted_at,declaration) values(cid,h.version,jsonb_build_object('full_name',h.package->>'nominee_name','honorary_package',h.package,'nomination_reference',h.reference,'honorary_screening',clean),h.submitted_at,'Controlled nomination only; nominee is not the applicant.');
 if not (array['nomination_letter','nominee_profile','contribution_evidence'] <@ nimena_v2.honorary_uploaded_categories(h.id,h.initiator_id)) or (h.pathway='council_led' and not ('council_motion'=any(nimena_v2.honorary_uploaded_categories(h.id,h.initiator_id)))) then raise exception 'Required private nomination files missing';end if;
 insert into nimena_v2.evidence(case_id,version,category,object_path,scan_state) select cid,h.version,split_part(o.name,'/',3),o.name,'pending' from storage.objects o where o.bucket_id='nimena-v2-evidence' and split_part(o.name,'/',1)=h.initiator_id::text and split_part(o.name,'/',2)=h.id::text and split_part(o.name,'/',3) in ('nomination_letter','nominee_profile','contribution_evidence','council_motion') and cardinality(string_to_array(o.name,'/'))=4 and split_part(o.name,'/',4) ~ '^[0-9a-f-]{36}_[A-Za-z0-9_-]{1,90}[.](jpg|png|pdf)
 update nimena_v2.honorary_intake set shared_case_id=cid,screening_actor=actor,screening_review=clean where id=h.id;
 insert into nimena_v2.recusal(case_id,actor_id,reason) select cid,d.user_id,'Nomination participant cannot act as independent institutional reviewer' from nimena_v2.honorary_nominators n join nimena_v2.directory d on d.person_id=n.person_id where n.nomination_id=h.id and n.version=h.version on conflict do nothing;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values
 (cid,h.version,'intake',actor,'Controlled Honorary nomination intake; no institutional verification',jsonb_build_object('test_only',true,'nomination_id',h.id)),
 (cid,h.version,'initial_finance',actor,'No nomination processing fee; controlled intake only',jsonb_build_object('test_only',true,'no_initial_fee',true)),
 (cid,h.version,'nomination',actor,'Controlled nomination authority review; not conferment',clean);
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(cid,h.version,actor,'secretariat','honorary_screening_recorded','submitted','screening',btrim(p_review->>'note'),jsonb_build_object('test_only',true,'document_verification_pending',true));
 insert into nimena_v2.operations_audit(actor_id,action,details) values(actor,'honorary_shared_case_created',jsonb_build_object('case_id',cid,'version',h.version,'test_only',true));
 return cid;
end $function$
;
 insert into nimena_v2.assignments(case_id,office,user_id) values(cid,'secretariat',actor);
 update nimena_v2.honorary_intake set shared_case_id=cid,screening_actor=actor,screening_review=clean where id=h.id;
 insert into nimena_v2.recusal(case_id,actor_id,reason) select cid,d.user_id,'Nomination participant cannot act as independent institutional reviewer' from nimena_v2.honorary_nominators n join nimena_v2.directory d on d.person_id=n.person_id where n.nomination_id=h.id and n.version=h.version on conflict do nothing;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values
 (cid,h.version,'intake',actor,'Controlled Honorary nomination intake; no institutional verification',jsonb_build_object('test_only',true,'nomination_id',h.id)),
 (cid,h.version,'initial_finance',actor,'No nomination processing fee; controlled intake only',jsonb_build_object('test_only',true,'no_initial_fee',true)),
 (cid,h.version,'nomination',actor,'Controlled nomination authority review; not conferment',clean);
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(cid,h.version,actor,'secretariat','honorary_screening_recorded','submitted','screening',btrim(p_review->>'note'),jsonb_build_object('test_only',true,'document_verification_pending',true));
 insert into nimena_v2.operations_audit(actor_id,action,details) values(actor,'honorary_shared_case_created',jsonb_build_object('case_id',cid,'version',h.version,'test_only',true));
 return cid;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.honorary_workspace()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); me uuid; staff boolean; result jsonb;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'MFA required';end if;
 select person_id into me from nimena_v2.directory where user_id=actor and nimena_v2.honorary_eligible(person_id,false);
 staff:=exists(select 1 from nimena_v2.appointments where user_id=actor and office='secretariat' and revoked_at is null and starts_at<=now() and (ends_at is null or ends_at>now()));
 return jsonb_build_object('can_fellow',me is not null,'can_council',staff,'eligible',case when me is not null then coalesce((select jsonb_agg(jsonb_build_object('id',d.person_id,'name',d.display_name,'number',d.membership_number,'source',d.fellowship_source) order by d.display_name) from nimena_v2.directory d where d.person_id<>me and nimena_v2.honorary_eligible(d.person_id,true)),'[]'::jsonb) else '[]'::jsonb end,
 'records',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select h.id,h.reference,h.pathway,h.version,h.stage,h.package,h.created_at,h.submitted_at,h.shared_case_id,case when h.initiator_id=actor then coalesce((select jsonb_agg(jsonb_build_object('category',split_part(o.name,'/',3),'name',split_part(o.name,'/',4)) order by o.name) from storage.objects o where o.bucket_id='nimena-v2-evidence' and split_part(o.name,'/',1)=actor::text and split_part(o.name,'/',2)=h.id::text and split_part(o.name,'/',3) in ('nomination_letter','nominee_profile','contribution_evidence','council_motion')),'[]'::jsonb) else '[]'::jsonb end as files,(select c.stage from nimena_v2.cases c where c.id=h.shared_case_id) as shared_stage,(staff and h.initiator_id<>actor and h.shared_case_id is null and h.stage in ('screening_pending','authority_pending') and not exists(select 1 from nimena_v2.honorary_nominators sn join nimena_v2.directory sd on sd.person_id=sn.person_id where sn.nomination_id=h.id and sn.version=h.version and sd.user_id=actor)) as can_screen,h.initiator_id=actor as owned,
 exists(select 1 from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and n.person_id=me and n.endorsed_at is null) as can_endorse,
 coalesce((select jsonb_agg(jsonb_build_object('name',d.display_name,'endorsed',n.endorsed_at is not null,'eligible',nimena_v2.honorary_eligible(n.person_id,false)) order by d.display_name) from nimena_v2.honorary_nominators n join nimena_v2.directory d on d.person_id=n.person_id where n.nomination_id=h.id and n.version=h.version),'[]'::jsonb) as nominators
 from nimena_v2.honorary_intake h where (h.initiator_id=actor and (me is not null or staff)) or (h.submitted_at is not null and ((me is not null and exists(select 1 from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and n.person_id=me)) or staff))
 order by h.created_at desc limit 100) x),'[]'::jsonb));
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.can_read_review_object(p_path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select exists(select 1 from nimena_v2.evidence e where e.object_path=p_path and (e.scan_state='clean' or (e.scan_state='pending' and exists(select 1 from nimena_v2.cases c where c.id=e.case_id and c.grade<>'honorary' and c.test_only))) and nimena_v2.can_review_case(e.case_id,e.version,null));
$function$
;
CREATE OR REPLACE FUNCTION nimena_v2.review_evidence_path(p_case uuid, p_version integer, p_office text, p_evidence uuid)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); result text;
begin
 if p_office is null or not nimena_v2.can_review_case(p_case,p_version,p_office) then raise exception 'Authorized assigned reviewer with MFA required'; end if;
 select object_path into result from nimena_v2.evidence where id=p_evidence and case_id=p_case and version=p_version and (scan_state='clean' or (scan_state='pending' and exists(select 1 from nimena_v2.cases c where c.id=p_case and c.grade<>'honorary' and c.test_only)));
 return result;
end $function$
;
notify pgrst,'reload schema';