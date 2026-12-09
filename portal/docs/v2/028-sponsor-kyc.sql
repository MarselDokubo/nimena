alter table nimena_v2.endorsements add column slot smallint check(slot in (1,2)),add column requested_at timestamptz not null default now(),add column responded_at timestamptz;
create unique index sponsor_active_slot on nimena_v2.endorsements(case_id,version,slot) where state in ('requested','under_review','clarification_required','endorsed');
create function nimena_v2.sponsor_eligible(p_case uuid,p_person uuid,p_new boolean) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from nimena_v2.cases c join nimena_v2.directory d on d.person_id=p_person join auth.users u on u.id=d.user_id join nimena_v2.test_access t on t.user_id=d.user_id and t.enabled
 where c.id=p_case and c.test_only and c.discarded_at is null and c.grade in ('corporate','fellow') and d.user_id<>c.initiator_id and d.user_id is distinct from c.applicant_id and (not p_new or d.available) and d.financial_valid_until>now() and nullif(btrim(d.verification_reference),'') is not null and nullif(btrim(d.membership_number),'') is not null
 and exists(select 1 from public.user_roles r where r.user_id=d.user_id and r.role='member' and r.revoked_at is null)
 and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())
 and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=d.user_id)
 and (case when c.grade='corporate' then d.grade='corporate' else d.fellowship_source in ('NIMENA','NSE') and d.fellowship_verified_until>now() end));
$$;
revoke all on function nimena_v2.sponsor_eligible(uuid,uuid,boolean) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION nimena_v2.sponsorship_clear(p_case uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select case
 when c.grade in ('student','graduate','associate') then true
 when c.grade='honorary' and c.intake='council_led' then nimena_v2.has_clearance(c.id,c.version,'nomination')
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
create function nimena_v2.sponsor_owner_view(p_case uuid,p_version integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case and version=p_version and initiator_id=actor and applicant_id=actor and test_only and discarded_at is null and grade in ('corporate','fellow');
 if not found then raise exception 'Owned sponsorship application required';end if;
 return jsonb_build_object('clear',nimena_v2.sponsorship_clear(c.id),'editable',c.stage in ('draft','submitted','screening'),'eligible',coalesce((select jsonb_agg(jsonb_build_object('id',d.person_id,'name',d.display_name,'number',d.membership_number,'grade',d.grade,'fellowship',d.fellowship_source) order by d.display_name) from nimena_v2.directory d where nimena_v2.sponsor_eligible(c.id,d.person_id,true)),'[]'::jsonb),
 'requests',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'person_id',e.person_id,'slot',e.slot,'name',d.display_name,'state',e.state,'eligible',nimena_v2.sponsor_eligible(c.id,e.person_id,false),'requested_at',e.requested_at,'responded_at',e.responded_at) order by e.slot,e.requested_at desc) from nimena_v2.endorsements e join nimena_v2.directory d on d.person_id=e.person_id where e.case_id=c.id and e.version=c.version),'[]'::jsonb));
end $$;
create function nimena_v2.notify_sponsor(p_case uuid,p_version integer,p_endorsement uuid,p_actor uuid) returns void language plpgsql set search_path='' as $$
declare c nimena_v2.cases%rowtype; recipient uuid; ev bigint;
begin
 select * into strict c from nimena_v2.cases where id=p_case and version=p_version;
 select d.user_id into recipient from nimena_v2.endorsements e join nimena_v2.directory d on d.person_id=e.person_id where e.id=p_endorsement and e.case_id=c.id and e.version=c.version and e.state='requested' and nimena_v2.sponsor_eligible(c.id,e.person_id,false);
 if recipient is null or c.stage not in ('submitted','screening') then return;end if;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,p_actor,'initiator','sponsor_request',c.stage,c.stage,'Sponsorship request sent for current submitted version.',jsonb_build_object('endorsement_id',p_endorsement)) returning id into ev;
 insert into nimena_v2.outbox(event_id,recipient_id,kind) values(ev,recipient,'sponsor_request');
end $$;
revoke all on function nimena_v2.notify_sponsor(uuid,integer,uuid,uuid) from public,anon,authenticated;
create function nimena_v2.select_sponsor(p_case uuid,p_version integer,p_slot integer,p_person uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; e nimena_v2.endorsements%rowtype; result uuid;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.initiator_id<>actor or c.applicant_id is distinct from actor or c.discarded_at is not null or not c.test_only or c.stage not in ('draft','submitted','screening') or c.grade not in ('corporate','fellow') or p_slot is null or p_slot not in (1,2) then raise exception 'Owned editable sponsorship case required';end if;
 if not nimena_v2.sponsor_eligible(c.id,p_person,true) then raise exception 'Current eligible opt-in sponsor required';end if;
 if exists(select 1 from nimena_v2.endorsements where case_id=c.id and version=c.version and person_id=p_person) then raise exception 'Sponsor already requested for this version';end if;
 select * into e from nimena_v2.endorsements where case_id=c.id and version=c.version and slot=p_slot and state in ('requested','under_review','clarification_required','endorsed') for update;
 if found then
 if e.state='endorsed' and nimena_v2.sponsor_eligible(c.id,e.person_id,false) then raise exception 'Current valid endorsement cannot be replaced';end if;
 update nimena_v2.endorsements set state='replaced',responded_at=now() where id=e.id;
 end if;
 insert into nimena_v2.endorsements(case_id,version,person_id,slot) values(c.id,c.version,p_person,p_slot) returning id into result;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'initiator','select_sponsor',c.stage,c.stage,'Sponsor selected for current version; endorsement pending.',jsonb_build_object('endorsement_id',result,'slot',p_slot,'previous_id',e.id));
 if c.stage in ('submitted','screening') then perform nimena_v2.notify_sponsor(c.id,c.version,result,actor);end if;
 return result;
end $$;
create function nimena_v2.sponsor_can_read(p_case uuid,p_version integer,p_evidence uuid default null) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((auth.jwt()->>'aal')='aal2',false) and exists(select 1 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version join nimena_v2.endorsements e on e.case_id=c.id and e.version=c.version join nimena_v2.directory d on d.person_id=e.person_id
 where c.id=p_case and c.version=p_version and c.stage in ('submitted','screening','committee_review','committee_chair','board_review','board_chair','national_chair','council','final_list','conditions') and v.submitted_at is not null and d.user_id=auth.uid() and e.state in ('requested','under_review','clarification_required','endorsed') and nimena_v2.sponsor_eligible(c.id,e.person_id,false)
 and (p_evidence is null or exists(select 1 from nimena_v2.evidence f where f.id=p_evidence and f.case_id=c.id and f.version=c.version and f.category in ('academic','enrolment','employment','competency','sea_service','safety','portfolio','cpd') and f.scan_state<>'rejected')));
$$;
revoke all on function nimena_v2.sponsor_can_read(uuid,integer,uuid) from public,anon,authenticated;
create function nimena_v2.sponsor_queue() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor();
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' then return '[]'::jsonb;end if;
 return coalesce((select jsonb_agg(jsonb_build_object('case_id',c.id,'version',c.version,'reference',c.reference,'grade',c.grade,'route',c.route,'name',v.snapshot->>'full_name','state',e.state,'request_id',e.id) order by e.requested_at desc) from nimena_v2.endorsements e join nimena_v2.directory d on d.person_id=e.person_id and d.user_id=actor join nimena_v2.cases c on c.id=e.case_id and c.version=e.version join nimena_v2.versions v on v.case_id=c.id and v.version=c.version where nimena_v2.sponsor_can_read(c.id,c.version,null)),'[]'::jsonb);
end $$;
create function nimena_v2.sponsor_detail(p_case uuid,p_version integer) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); result jsonb;
begin
 if not nimena_v2.sponsor_can_read(p_case,p_version,null) then raise exception 'Current assigned sponsor with MFA required';end if;
 select jsonb_build_object('id',c.id,'version',c.version,'reference',c.reference,'grade',c.grade,'route',c.route,'stage',c.stage,'name',v.snapshot->>'full_name','qualifications',v.snapshot->'qualification_records','experience',v.snapshot->'experience_records','contributions',v.snapshot->>'contributions','request_id',e.id,'state',e.state,'evidence',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'category',f.category,'name',split_part(f.object_path,'/',4),'scan_state',f.scan_state) order by f.id) from nimena_v2.evidence f where f.case_id=c.id and f.version=c.version and nimena_v2.sponsor_can_read(c.id,c.version,f.id)),'[]'::jsonb)) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version join nimena_v2.endorsements e on e.case_id=c.id and e.version=c.version join nimena_v2.directory d on d.person_id=e.person_id and d.user_id=actor where c.id=p_case and e.state in ('requested','under_review','clarification_required','endorsed');
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note) select id,version,actor,'sponsor','sponsor_view',stage,stage,'Assigned sponsor viewed limited current application information.' from nimena_v2.cases where id=p_case;
 return result;
end $$;
create function nimena_v2.sponsor_response(p_case uuid,p_version integer,p_request uuid,p_outcome text,p_attestation jsonb) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; e nimena_v2.endorsements%rowtype; k text; ev bigint;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or not nimena_v2.sponsor_can_read(p_case,p_version,null) or p_outcome is null or p_outcome not in ('endorsed','clarification_required','declined','withdrawn') then raise exception 'Current assigned sponsor with MFA required';end if;
 select en.* into e from nimena_v2.endorsements en join nimena_v2.directory d on d.person_id=en.person_id and d.user_id=actor where en.id=p_request and en.case_id=c.id and en.version=c.version for update of en;
 if not found or e.state not in ('requested','under_review','clarification_required','endorsed') or (e.state='endorsed' and p_outcome<>'withdrawn') or (e.state<>'endorsed' and p_outcome='withdrawn') then raise exception 'Invalid endorsement response';end if;
 if jsonb_typeof(p_attestation) is distinct from 'object' or octet_length(p_attestation::text)>16000 or length(btrim(coalesce(p_attestation->>'comments',''))) not between 3 and 2000 then raise exception 'Response comments required';end if;
 if p_outcome='endorsed' then
 if not p_attestation @> '{"supports":true,"reviewed_version":true,"conflict_free":true}'::jsonb then raise exception 'Explicit endorsement and conflict confirmation required';end if;
 foreach k in array array['relationship','acquaintance','capacity','professional_basis','character_competence','discrepancies'] loop
 if length(btrim(coalesce(p_attestation->>k,''))) not between 1 and 2000 then raise exception 'Missing KYC field: %',k;end if;
 end loop;
 if c.grade='fellow' and not p_attestation @> '{"knows_work_character":true,"fit_and_proper":true,"information_accurate":true}'::jsonb then raise exception 'All Fellowship attestations required';end if;
 end if;
 update nimena_v2.endorsements set state=p_outcome,attestation=case when p_outcome='withdrawn' then attestation else p_attestation end,responded_at=now(),endorsed_at=case when p_outcome='endorsed' then now() else endorsed_at end where id=e.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'sponsor','sponsor_'||p_outcome,c.stage,c.stage,'Sponsor response recorded; confidential notes retained separately.',jsonb_build_object('endorsement_id',e.id,'outcome',p_outcome)) returning id into ev;
 insert into nimena_v2.outbox(event_id,recipient_id,kind) values(ev,c.initiator_id,'sponsor_status_changed');
end $$;
create function nimena_v2.sponsor_evidence_path(p_case uuid,p_version integer,p_evidence uuid) returns text language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); result text;
begin
 if not nimena_v2.sponsor_can_read(p_case,p_version,p_evidence) then raise exception 'Assigned sponsor evidence access required';end if;
 select object_path into result from nimena_v2.evidence where id=p_evidence and case_id=p_case and version=p_version;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) select id,version,actor,'sponsor','sponsor_evidence_access',stage,stage,'Assigned sponsor requested permitted evidence.',jsonb_build_object('evidence_id',p_evidence) from nimena_v2.cases where id=p_case;
 return result;
end $$;
create function nimena_v2.can_read_sponsor_object(p_path text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from nimena_v2.evidence e where e.object_path=p_path and nimena_v2.sponsor_can_read(e.case_id,e.version,e.id));
$$;
revoke all on function nimena_v2.can_read_sponsor_object(text) from public,anon,authenticated;
grant execute on function nimena_v2.can_read_sponsor_object(text) to authenticated;
create policy v2_sponsor_limited_read on storage.objects for select to authenticated using(bucket_id='nimena-v2-evidence' and nimena_v2.can_read_sponsor_object(name));
create function public.v2_sponsor_owner_view(p_case uuid,p_version integer) returns jsonb language sql security invoker set search_path='' as $$ select nimena_v2.sponsor_owner_view(p_case,p_version) $$;
revoke all on function nimena_v2.sponsor_owner_view(uuid,integer),public.v2_sponsor_owner_view(uuid,integer) from public,anon,authenticated;
grant execute on function nimena_v2.sponsor_owner_view(uuid,integer),public.v2_sponsor_owner_view(uuid,integer) to authenticated;
create function public.v2_select_sponsor(p_case uuid,p_version integer,p_slot integer,p_person uuid) returns uuid language sql security invoker set search_path='' as $$ select nimena_v2.select_sponsor(p_case,p_version,p_slot,p_person) $$;
revoke all on function nimena_v2.select_sponsor(uuid,integer,integer,uuid),public.v2_select_sponsor(uuid,integer,integer,uuid) from public,anon,authenticated;
grant execute on function nimena_v2.select_sponsor(uuid,integer,integer,uuid),public.v2_select_sponsor(uuid,integer,integer,uuid) to authenticated;
create function public.v2_sponsor_queue() returns jsonb language sql security invoker set search_path='' as $$ select nimena_v2.sponsor_queue() $$;
revoke all on function nimena_v2.sponsor_queue(),public.v2_sponsor_queue() from public,anon,authenticated;
grant execute on function nimena_v2.sponsor_queue(),public.v2_sponsor_queue() to authenticated;
create function public.v2_sponsor_detail(p_case uuid,p_version integer) returns jsonb language sql security invoker set search_path='' as $$ select nimena_v2.sponsor_detail(p_case,p_version) $$;
revoke all on function nimena_v2.sponsor_detail(uuid,integer),public.v2_sponsor_detail(uuid,integer) from public,anon,authenticated;
grant execute on function nimena_v2.sponsor_detail(uuid,integer),public.v2_sponsor_detail(uuid,integer) to authenticated;
create function public.v2_sponsor_response(p_case uuid,p_version integer,p_request uuid,p_outcome text,p_attestation jsonb) returns void language sql security invoker set search_path='' as $$ select nimena_v2.sponsor_response(p_case,p_version,p_request,p_outcome,p_attestation) $$;
revoke all on function nimena_v2.sponsor_response(uuid,integer,uuid,text,jsonb),public.v2_sponsor_response(uuid,integer,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function nimena_v2.sponsor_response(uuid,integer,uuid,text,jsonb),public.v2_sponsor_response(uuid,integer,uuid,text,jsonb) to authenticated;
create function public.v2_sponsor_evidence_path(p_case uuid,p_version integer,p_evidence uuid) returns text language sql security invoker set search_path='' as $$ select nimena_v2.sponsor_evidence_path(p_case,p_version,p_evidence) $$;
revoke all on function nimena_v2.sponsor_evidence_path(uuid,integer,uuid),public.v2_sponsor_evidence_path(uuid,integer,uuid) from public,anon,authenticated;
grant execute on function nimena_v2.sponsor_evidence_path(uuid,integer,uuid),public.v2_sponsor_evidence_path(uuid,integer,uuid) to authenticated;
notify pgrst,'reload schema';