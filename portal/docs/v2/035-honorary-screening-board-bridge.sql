
-- Controlled Honorary nomination bridge; no documents are marked verified by this migration.
alter table nimena_v2.honorary_intake add column screening_actor uuid references auth.users(id), add column shared_case_id uuid unique references nimena_v2.cases(id), add column screening_review jsonb;
create function nimena_v2.honorary_staff(p_actor uuid,p_office text) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from nimena_v2.appointments a join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled join auth.users u on u.id=a.user_id where a.user_id=p_actor and a.office=p_office and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()));
$$;
create function nimena_v2.honorary_nomination_current(p_case uuid,p_version integer) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from nimena_v2.honorary_intake h join nimena_v2.cases c on c.id=h.shared_case_id and c.version=h.version where c.id=p_case and c.version=p_version and c.grade='honorary' and c.test_only and c.discarded_at is null and h.screening_review is not null and h.submitted_at is not null and
 (case when h.pathway='council_led' then h.screening_review @> '{"motion_checked":true}'::jsonb else (select count(distinct n.person_id) from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and n.endorsed_at is not null and n.attestation @> '{"reviewed_version":true,"conflict_free":true,"not_nominee":true,"supports":true}'::jsonb and nimena_v2.honorary_eligible(n.person_id,false))>=2 end));
$$;
create function nimena_v2.honorary_document_gate(p_case uuid,p_version integer) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from nimena_v2.cases c where c.id=p_case and c.version=p_version and c.grade='honorary' and c.route='HF1' and c.test_only and c.discarded_at is null and nimena_v2.honorary_nomination_current(c.id,c.version)
 and array['nomination_letter','nominee_profile','contribution_evidence'] <@ array(select e.category from nimena_v2.evidence e where e.case_id=c.id and e.version=c.version)
 and (c.intake<>'council_led' or exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and category='council_motion'))
 and not exists(select 1 from nimena_v2.evidence e where e.case_id=c.id and e.version=c.version and (e.scan_state<>'clean' or e.verified_at is null or e.verified_by is null or e.sha256 is null or e.object_path is null or not exists(select 1 from storage.objects o where o.bucket_id='nimena-v2-evidence' and o.name=e.object_path))));
$$;
revoke all on function nimena_v2.honorary_staff(uuid,text),nimena_v2.honorary_nomination_current(uuid,integer),nimena_v2.honorary_document_gate(uuid,integer) from public,anon,authenticated;
create function nimena_v2.honorary_screen(p_id uuid,p_version integer,p_review jsonb) returns uuid language plpgsql security definer set search_path='' as $$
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
end $$;
create function nimena_v2.honorary_route(p_case uuid,p_version integer,p_note text,p_conflict_free boolean) returns text language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.grade<>'honorary' or c.route<>'HF1' or c.stage<>'screening' or c.version<>p_version or not c.test_only or p_conflict_free is distinct from true or not nimena_v2.can_review_case(c.id,c.version,'secretariat') or not nimena_v2.honorary_staff(actor,'secretariat') then raise exception 'Assigned independent Secretariat screening required';end if;
 if length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Reasons required';end if;
 if not nimena_v2.honorary_document_gate(c.id,c.version) then raise exception 'Nomination evidence must be scanned and independently verified';end if;
 insert into nimena_v2.assignments(case_id,office,user_id) select c.id,'board',a.user_id from nimena_v2.appointments a where a.office='board' and nimena_v2.honorary_staff(a.user_id,'board') and a.user_id<>actor and a.user_id<>c.initiator_id and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=a.user_id) on conflict do nothing;
 if not exists(select 1 from nimena_v2.assignments a where a.case_id=c.id and a.office='board' and a.revoked_at is null and a.user_id<>actor and a.user_id<>c.initiator_id and nimena_v2.honorary_staff(a.user_id,'board') and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=a.user_id)) then raise exception 'Separate assigned Board reviewer required';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'screening',actor,'Controlled honorary screening; evidence separately verified',jsonb_build_object('controlled_test',true,'document_review',true,'note',btrim(p_note))) on conflict(case_id,version,kind) do nothing;
 return nimena_v2.advance(c.id,c.version,'secretariat','route',p_note,true);
end $$;
create function public.v2_honorary_screen(p_id uuid,p_version integer,p_review jsonb) returns uuid language sql security invoker set search_path='' as $$ select nimena_v2.honorary_screen(p_id,p_version,p_review) $$;
create function public.v2_honorary_route(p_case uuid,p_version integer,p_note text,p_conflict_free boolean) returns text language sql security invoker set search_path='' as $$ select nimena_v2.honorary_route(p_case,p_version,p_note,p_conflict_free) $$;
revoke all on function nimena_v2.honorary_screen(uuid,integer,jsonb),public.v2_honorary_screen(uuid,integer,jsonb),nimena_v2.honorary_route(uuid,integer,text,boolean),public.v2_honorary_route(uuid,integer,text,boolean) from public,anon,authenticated;
grant execute on function nimena_v2.honorary_screen(uuid,integer,jsonb),public.v2_honorary_screen(uuid,integer,jsonb),nimena_v2.honorary_route(uuid,integer,text,boolean),public.v2_honorary_route(uuid,integer,text,boolean) to authenticated;

CREATE OR REPLACE FUNCTION nimena_v2.sponsorship_clear(p_case uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case
 when c.grade in ('student','graduate','associate') then true
 when c.grade='honorary' then nimena_v2.honorary_nomination_current(c.id,c.version) and nimena_v2.has_clearance(c.id,c.version,'nomination')
 else (select count(distinct d.person_id)>=2
 from nimena_v2.endorsements e join nimena_v2.directory d on d.person_id=e.person_id
 join auth.users u on u.id=d.user_id
 where e.case_id=c.id and e.version=c.version and e.state='endorsed' and e.endorsed_at is not null
 and e.attestation @> '{"supports":true,"reviewed_version":true,"conflict_free":true}'::jsonb
 and coalesce(length(btrim(e.attestation->>'relationship')),0)>0
 and coalesce(length(btrim(e.attestation->>'acquaintance')),0)>0
 and coalesce(length(btrim(e.attestation->>'professional_basis')),0)>0
 and coalesce(length(btrim(e.attestation->>'character_competence')),0)>0
 and e.attestation ? 'discrepancies'
 and exists(select 1 from public.user_roles ur where ur.user_id=d.user_id and ur.role='member' and ur.revoked_at is null) and exists(select 1 from nimena_v2.test_access t where t.user_id=d.user_id and t.enabled) and d.financial_valid_until>now() and length(btrim(d.verification_reference))>0
 and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())
 and d.user_id is distinct from c.applicant_id and d.user_id<>c.initiator_id and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=d.user_id)
 and (case when c.grade='corporate' then d.grade='corporate' else d.fellowship_source in ('NIMENA','NSE') and d.fellowship_verified_until>now() and e.attestation @> '{"knows_work_character":true,"fit_and_proper":true,"information_accurate":true}'::jsonb end))
 end from nimena_v2.cases c where c.id=p_case
$function$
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
 'records',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select h.id,h.reference,h.pathway,h.version,h.stage,h.package,h.created_at,h.submitted_at,h.shared_case_id,(select c.stage from nimena_v2.cases c where c.id=h.shared_case_id) as shared_stage,(staff and h.initiator_id<>actor and h.shared_case_id is null and h.stage in ('screening_pending','authority_pending') and not exists(select 1 from nimena_v2.honorary_nominators sn join nimena_v2.directory sd on sd.person_id=sn.person_id where sn.nomination_id=h.id and sn.version=h.version and sd.user_id=actor)) as can_screen,h.initiator_id=actor as owned,
 exists(select 1 from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and n.person_id=me and n.endorsed_at is null) as can_endorse,
 coalesce((select jsonb_agg(jsonb_build_object('name',d.display_name,'endorsed',n.endorsed_at is not null,'eligible',nimena_v2.honorary_eligible(n.person_id,false)) order by d.display_name) from nimena_v2.honorary_nominators n join nimena_v2.directory d on d.person_id=n.person_id where n.nomination_id=h.id and n.version=h.version),'[]'::jsonb) as nominators
 from nimena_v2.honorary_intake h where (h.initiator_id=actor and (me is not null or staff)) or (h.submitted_at is not null and ((me is not null and exists(select 1 from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and n.person_id=me)) or staff))
 order by h.created_at desc limit 100) x),'[]'::jsonb));
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.advance(p_case uuid, p_version integer, p_office text, p_action text, p_note text, p_conflict_free boolean)
 RETURNS text
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c nimena_v2.cases%rowtype; a nimena_v2.appointments%rowtype; actor uuid:=auth.uid(); target text; ordinary boolean; event_key bigint;
begin
 if actor is null or (auth.jwt()->>'aal') is distinct from 'aal2' or p_conflict_free is distinct from true then raise exception 'MFA and conflict declaration required'; end if;
 if not exists(select 1 from auth.users where id=actor and email_confirmed_at is not null and not is_anonymous and (banned_until is null or banned_until<=now())) then raise exception 'Verified active account required'; end if;
 if length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Decision reasons required'; end if;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.applicant_id=actor or c.initiator_id=actor then raise exception 'Unavailable or conflicted case'; end if;
 if exists(select 1 from nimena_v2.recusal where case_id=c.id and actor_id=actor) then raise exception 'Recused actor'; end if;
 select * into a from nimena_v2.appointments where user_id=actor and office=p_office and starts_at<=now() and (ends_at is null or ends_at>now()) and revoked_at is null;
 if not found then raise exception 'Current office appointment required'; end if;
 ordinary:=c.grade in ('student','graduate','associate','corporate');
 case
 when c.stage='submitted' and p_office='secretariat' and p_action='start_screening' then target:='screening';
 when c.stage='screening' and p_office='secretariat' and p_action='route' then target:=case when ordinary then 'committee_review' else 'board_review' end;
 when c.stage='committee_review' and ordinary and p_office='committee' and p_action='recommend' then target:='committee_chair';
 when c.stage='board_review' and not ordinary and p_office='board' and p_action='recommend' then target:='board_chair';
 when c.stage='committee_chair' and ordinary and p_office='committee_chair' and p_action='approve' then target:='national_chair';
 when c.stage='board_chair' and not ordinary and p_office='board_chair' and p_action='approve' then target:='national_chair';
 when c.stage='national_chair' and p_office='national_chair' and p_action='approve' then target:='council';
 -- Collective Council decisions and locked final lists require separate transaction services.
 -- Deliberately no single-person approval, list approval or activation shortcut here.
 when c.stage='screening' and p_office='secretariat' and p_action='request_information' then target:='awaiting_information';
 when ((c.stage='committee_chair' and ordinary and p_office='committee_chair') or (c.stage='board_chair' and not ordinary and p_office='board_chair') or (c.stage='national_chair' and p_office='national_chair')) and p_action='return_review' then target:=case when ordinary then 'committee_review' else 'board_review' end;
 else raise exception 'Invalid transition';
 end case;
 if not exists(select 1 from nimena_v2.versions where case_id=c.id and version=c.version and submitted_at is not null) then raise exception 'Submitted version required'; end if;
 if p_action in ('route','recommend','approve') then
   if c.grade='honorary' and not nimena_v2.honorary_document_gate(c.id,c.version) then raise exception 'Honorary nomination evidence or authority hold'; end if;
   if not nimena_v2.has_clearance(c.id,c.version,'intake') or not nimena_v2.has_clearance(c.id,c.version,'initial_finance') or not nimena_v2.has_clearance(c.id,c.version,'screening') then raise exception 'Intake, initial finance and screening clearance required'; end if;
   if not coalesce(nimena_v2.sponsorship_clear(c.id),false) then raise exception 'Sponsorship clearance required'; end if;
   if c.grade='honorary' and not nimena_v2.has_clearance(c.id,c.version,'nomination') then raise exception 'Nomination clearance required'; end if;
   if not (p_action in ('route','recommend','approve') and c.test_only and c.grade in ('student','graduate','associate','corporate','fellow') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5','F1') and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='screening' and revoked_at is null and details @> '{"controlled_test":true,"document_review":true}'::jsonb) and nimena_v2.test_evidence_complete(c.id,c.version) and (p_action='route' or exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null and details @> '{"controlled_test":true,"collective_record":true}'::jsonb))) then
   if not exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version) or exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and (scan_state<>'clean' or verified_at is null or sha256 is null)) then raise exception 'Evidence verification incomplete'; end if;
 end if;
   if p_action in ('recommend','approve') and not nimena_v2.has_clearance(c.id,c.version,'review_body') then raise exception 'Recorded collective recommendation required'; end if;
 end if;
 if c.test_only and ((c.grade in ('student','graduate','associate','corporate','fellow') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5','F1')) or (c.grade='honorary' and c.route='HF1')) and p_action in ('recommend','approve') then
  if p_office not in ('committee','board') and exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and actor_id=actor and office<>p_office and action in ('recommend','approve','record_collective_test')) then raise exception 'Separate approving officer required'; end if;
  perform nimena_v2.assign_test_next_office(c.id,target,actor);
 end if;
 if p_action='return_review' then
   update nimena_v2.clearances set revoked_at=now() where case_id=c.id and version=c.version and kind in ('review_body','council','final_list','conditions','final_finance','recognition') and revoked_at is null;
 end if;
 update nimena_v2.cases set stage=target where id=c.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority)
 values(c.id,c.version,actor,p_office,p_action,c.stage,target,btrim(p_note),jsonb_build_object('appointment',a.authority,'starts_at',a.starts_at,'ends_at',a.ends_at,'conflict_free',true)) returning id into event_key;
 insert into nimena_v2.outbox(event_id,recipient_id,kind) values(event_key,c.initiator_id,'case_status_changed');
 return target;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.record_collective_test(p_case uuid, p_version integer, p_record jsonb, p_conflict_free boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; rid uuid; k text; dt date; n integer; f integer; against integer; abst integer; rec integer; body_office text; body_stage text;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 body_office:=case when c.grade in ('fellow','honorary') then 'board' else 'committee' end;
 body_stage:=case when c.grade in ('fellow','honorary') then 'board_review' else 'committee_review' end;
 if not found or c.stage<>body_stage or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow','honorary') or not nimena_v2.can_review_case(p_case,p_version,body_office) or p_conflict_free is distinct from true then raise exception 'Assigned review-body controlled test review required';end if;
 if not coalesce(nimena_v2.sponsorship_clear(c.id),false) then raise exception 'Sponsorship clearance required';end if;
 if not (case when c.grade='honorary' then nimena_v2.honorary_document_gate(c.id,c.version) else nimena_v2.test_evidence_complete(c.id,c.version) end) or not nimena_v2.has_clearance(c.id,c.version,'screening') then raise exception 'Current screening required';end if;
 if jsonb_typeof(p_record) is distinct from 'object' or not p_record @> '{"quorum_confirmed":true,"participation_confirmed":true,"test_only_confirmed":true}'::jsonb then raise exception 'Collective test governance confirmations required';end if;
 foreach k in array array['meeting_reference','resolution_reference','evidence_reference','governance_reference','note'] loop
 if length(btrim(coalesce(p_record->>k,''))) not between 3 and (case when k='note' then 2000 else 300 end) then raise exception 'Missing collective record field: %',k;end if;
 end loop;
 dt:=(p_record->>'meeting_date')::date;
 if dt is null or dt>current_date then raise exception 'Invalid meeting date';end if;
 n:=(p_record->>'participants')::integer;f:=(p_record->>'votes_for')::integer;against:=(p_record->>'votes_against')::integer;abst:=(p_record->>'abstentions')::integer;rec:=(p_record->>'recusals')::integer;
 if n is null or f is null or against is null or abst is null or rec is null or n not between 2 and 10000 or least(f,against,abst,rec)<0 or f+against+abst+rec<>n or f+against=0 then raise exception 'Invalid participation record';end if;
 if body_office='board' and 3*f<2*(f+against) then raise exception 'Board recommendation requires two-thirds of members present and voting';end if;
 if p_record->>'outcome' not in ('recommend','recommend_refusal','defer','clarify') or length(coalesce(p_record->>'conditions',''))>2000 then raise exception 'Invalid recommendation';end if;
 insert into nimena_v2.collective_test_records(case_id,version,office,meeting_reference,resolution_reference,meeting_date,evidence_reference,governance_reference,participants,votes_for,votes_against,abstentions,recusals,outcome,conditions,note,recorded_by)
 values(c.id,c.version,body_office,btrim(p_record->>'meeting_reference'),btrim(p_record->>'resolution_reference'),dt,btrim(p_record->>'evidence_reference'),btrim(p_record->>'governance_reference'),n,f,against,abst,rec,p_record->>'outcome',coalesce(p_record->>'conditions',''),btrim(p_record->>'note'),actor) returning id into rid;
 update nimena_v2.clearances set revoked_at=now() where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,body_office,'record_collective_test',body_stage,body_stage,'Controlled meeting record saved; no institutional approval.',jsonb_build_object('record_id',rid,'outcome',p_record->>'outcome','controlled_test',true));
 return rid;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.forward_collective_test(p_case uuid, p_version integer, p_note text, p_conflict_free boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; r nimena_v2.collective_test_records%rowtype; body_office text; body_stage text;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 body_office:=case when c.grade in ('fellow','honorary') then 'board' else 'committee' end;
 body_stage:=case when c.grade in ('fellow','honorary') then 'board_review' else 'committee_review' end;
 if not found or c.stage<>body_stage or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow','honorary') or not nimena_v2.can_review_case(p_case,p_version,body_office) or p_conflict_free is distinct from true then raise exception 'Assigned review-body controlled test review required';end if;
 select * into r from nimena_v2.collective_test_records where case_id=c.id and version=c.version and office=body_office order by recorded_at desc,id desc limit 1;
 if not found or r.outcome<>'recommend' or exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and action='return_review' and created_at>=r.recorded_at) then raise exception 'Current positive collective test recommendation required';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'review_body',actor,'Controlled collective test record only; no institutional authority',jsonb_build_object('controlled_test',true,'collective_record',true,'record_id',r.id,'meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'conditions',r.conditions))
 on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.advance(c.id,c.version,body_office,'recommend',p_note,true);
end $function$
;
notify pgrst,'reload schema';
