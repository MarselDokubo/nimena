-- Staged shared-database test upgrade; requires 009–011. No role assignments or fake directory entries.
begin;
alter table nimena_v3_config.actors drop constraint actors_role_check,
 add constraint actors_role_check check(role in ('applicant','nominator','reviewer','benefactor','sponsor'));
alter table nimena_v3_config.dual_test_identities drop constraint dual_test_identities_allowed_role_check,
 add constraint dual_test_identities_allowed_role_check check(allowed_role in ('applicant','nominator','reviewer','benefactor','sponsor'));
create table nimena_v3_config.professional_endorsements(
 id uuid primary key default gen_random_uuid(),case_id uuid not null,case_revision integer not null,
 person_id uuid not null references nimena_v2.directory(person_id),sponsor_id uuid not null references auth.users(id),
 slot smallint not null check(slot in (1,2)),
 state text not null default 'requested' check(state in ('requested','clarification_required','endorsed','declined','withdrawn','replaced')),
 requested_at timestamptz not null default now(),responded_at timestamptz,
 foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create unique index v3_sponsor_active_slot on nimena_v3_config.professional_endorsements(case_id,case_revision,slot)
 where state in ('requested','clarification_required','endorsed');
create unique index v3_sponsor_active_person on nimena_v3_config.professional_endorsements(case_id,case_revision,sponsor_id)
 where state in ('requested','clarification_required','endorsed');
create table nimena_v3_config.professional_endorsement_events(
 id bigint generated always as identity primary key,request_id uuid not null references nimena_v3_config.professional_endorsements(id),
 actor_id uuid not null references auth.users(id),action text not null,details jsonb not null default '{}',
 public_message text,recorded_at timestamptz not null default now());
alter table nimena_v3_config.professional_endorsements enable row level security;
alter table nimena_v3_config.professional_endorsement_events enable row level security;
revoke all on nimena_v3_config.professional_endorsements,nimena_v3_config.professional_endorsement_events from public,anon,authenticated,service_role;
-- Read the existing V2 verified opt-in directory, not applicant-supplied names or balances.
-- Use existing financial and Fellowship validity periods; do not invent policy intervals.
create function nimena_v3_config.professional_sponsor_eligible(p_case uuid,p_person uuid,p_new boolean)
returns boolean language sql stable set search_path='' as $$
select exists(
 select 1 from nimena_v3_config.intake_cases c
 join nimena_v2.directory d on d.person_id=p_person
 join nimena_v3_config.actors a on a.user_id=d.user_id and a.enabled and a.role='sponsor'
 join nimena_v3_config.dual_test_identities x on x.user_id=d.user_id and x.allowed_role='sponsor'
 join nimena_v2.test_access t on t.user_id=d.user_id and t.enabled
 join auth.users u on u.id=d.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 and (u.banned_until is null or u.banned_until<now())
 where c.id=p_case and c.grade in ('corporate','fellow') and d.user_id<>c.owner_id
 and (not p_new or d.available) and d.financial_valid_until>now()
 and coalesce(length(btrim(d.verification_reference)),0)>0 and coalesce(length(btrim(d.membership_number)),0)>0
 and exists(select 1 from public.user_roles r where r.user_id=d.user_id and r.role='member' and r.revoked_at is null)
 and case when c.grade='corporate' then d.grade='corporate'
 else d.fellowship_source='NIMENA' and d.fellowship_verified_until>now() end);
$$;
-- Only the exact current submitted revision counts. Recompute at every future approval transition.
-- Honorary is deliberately held: a separate authorised nomination gate is required.
create function nimena_v3_config.professional_sponsorship_clear(p_case uuid)
returns boolean language sql stable set search_path='' as $$
select coalesce((select case
 when c.grade in ('student','graduate','associate') then true
 when c.grade not in ('corporate','fellow') or c.state<>'test_ready' then false
 when exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing')) then false
 else (select count(distinct e.sponsor_id)=2 and count(distinct e.slot)=2
 from nimena_v3_config.professional_endorsements e
 join nimena_v2.directory d on d.person_id=e.person_id and d.user_id=e.sponsor_id
 where e.case_id=c.id and e.case_revision=c.revision and e.state='endorsed'
 and nimena_v3_config.professional_sponsor_eligible(c.id,e.person_id,false)
 and exists(select 1 from nimena_v3_config.professional_endorsement_events v
 where v.request_id=e.id and v.actor_id=e.sponsor_id and v.action='endorsed'
 and v.details->'attestation' @> '{"reviewed_version":true,"supports":true,"conflict_free":true,"knows_work_character":true,"fit_and_proper":true,"information_accurate":true}'::jsonb))
 end from nimena_v3_config.intake_cases c where c.id=p_case),false);
$$;
-- Project only approved professional fields; do not expose evidence references or registrations' identifying numbers.
create function nimena_v3_config.sponsor_records(p_payload jsonb) returns jsonb
language plpgsql immutable set search_path='' as $$
declare k text; row_data jsonb; rows_data jsonb; cleaned jsonb; result jsonb:='{}'; allowed text[];
begin
 foreach k in array array['qualification_records','experience_records','professional_memberships','engineering_registrations','maritime_credentials','sea_service_records','publication_records','agm_attendance_records','institutional_service_records'] loop
  if jsonb_typeof(p_payload->k) is distinct from 'string' then continue;end if;
  begin rows_data:=(p_payload->>k)::jsonb;exception when invalid_text_representation then continue;end;
  if jsonb_typeof(rows_data)<>'array' then continue;end if;
  allowed:=case k
    when 'qualification_records' then array['institution','qualification','discipline','award_year','status']
    when 'experience_records' then array['employer','position','practice_type','start_date','end_date','current','responsibilities','projects']
    when 'professional_memberships' then array['body','grade','effective_date']
    when 'engineering_registrations' then array['council']
    when 'maritime_credentials' then array['authority','level','stcw','issued_date','expiry_date']
    when 'sea_service_records' then array['vessel','vessel_type','rank','start_date','end_date','engine_power','duties']
    when 'publication_records' then array['title','authors','outlet','publication_date','citation']
    when 'agm_attendance_records' then array['event','attendance_date']
    else array['activity','role','start_date','end_date','contribution'] end;
  cleaned:='[]';
  for row_data in select value from jsonb_array_elements(rows_data) loop
   if jsonb_typeof(row_data)<>'object' then continue;end if;
   cleaned:=cleaned||jsonb_build_array((select coalesce(jsonb_object_agg(j.key,j.value),'{}') from jsonb_each(row_data) j where j.key=any(allowed) and jsonb_typeof(j.value) in ('string','boolean','number')));
  end loop;
  result:=result||jsonb_build_object(k,cleaned::text);
 end loop;
 return result;
end$$;
revoke all on function nimena_v3_config.sponsor_records(jsonb) from public,anon,authenticated,service_role;
create function nimena_v3_config.professional_sponsor_dispatch(op text,p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); ar text; c nimena_v3_config.intake_cases%rowtype;
 e nimena_v3_config.professional_endorsements%rowtype; member_row nimena_v2.directory%rowtype;
 d jsonb; result jsonb; snap jsonb; cid uuid; rid uuid; k text; outcome text; slot_no integer;
 att jsonb; msg text; active boolean; own boolean; sponsor_valid boolean;
begin
 select a.role into ar from nimena_v3_config.actors a join auth.users x on x.id=a.user_id
 where a.user_id=u and a.enabled and x.email_confirmed_at is not null and not coalesce(x.is_anonymous,false)
 and (x.banned_until is null or x.banned_until<now());
 if ar is null then raise exception 'Verified actor required' using errcode='42501';end if;
 if ar='sponsor' and op='catalog' then return jsonb_build_object('role','sponsor');end if;
 if op='sponsor_queue' then
  if ar<>'sponsor' or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Sponsor MFA required';end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',pe.id,'case_id',qc.id,'revision',qc.revision,'grade',qc.grade,'route',qc.route_code,
  'name',coalesce(nullif(qc.payload->>'name',''),'Applicant'),'state',pe.state) order by pe.requested_at desc)
  from nimena_v3_config.professional_endorsements pe join nimena_v3_config.intake_cases qc on qc.id=pe.case_id and qc.revision=pe.case_revision
  join nimena_v2.directory sd on sd.person_id=pe.person_id and sd.user_id=pe.sponsor_id
  where pe.sponsor_id=u and pe.state in ('requested','clarification_required','endorsed') and qc.state='test_ready'
  and nimena_v3_config.professional_sponsor_eligible(qc.id,pe.person_id,false)
  and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=qc.id and q.state in ('requested','editing'))),'[]'::jsonb);
 end if;
 if ar='sponsor' and op not in ('sponsor_detail','sponsor_respond') then raise exception 'Sponsor operation unavailable';end if;
 if op not in ('sponsor_detail','sponsor_respond','sponsor_select','sponsor_clarify','detail','professional_finding','cm3') then
  return nimena_v3_config.correction_dispatch(op,p);end if;
 cid:=(p->>'case_id')::uuid;
 select * into c from nimena_v3_config.intake_cases where id=cid for update;
 if not found then raise exception 'Case unavailable';end if;
 own:=c.owner_id=u;
 active:=c.state='test_ready' and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=cid and q.state in ('requested','editing'));
 if op in ('sponsor_detail','sponsor_respond') then
  if ar<>'sponsor' or auth.jwt()->>'aal' is distinct from 'aal2' or not active or own then raise exception 'Current independent sponsor required';end if;
  select pe.* into e from nimena_v3_config.professional_endorsements pe join nimena_v2.directory sd on sd.person_id=pe.person_id and sd.user_id=pe.sponsor_id
   where pe.case_id=cid and pe.case_revision=c.revision and pe.sponsor_id=u and pe.state in ('requested','clarification_required','endorsed') for update of pe;
  if not found or not nimena_v3_config.professional_sponsor_eligible(cid,e.person_id,false) then raise exception 'Sponsor assignment or standing unavailable';end if;
  if op='sponsor_detail' then
   select content->'payload' into snap from nimena_v3_config.intake_snapshots where case_id=cid and revision=c.revision and content->>'state'='test_ready';
   if snap is null then raise exception 'Submitted snapshot unavailable';end if;
   -- Only necessary professional records. No contact details, financial data, passport, storage paths or other sponsor notes.
   return jsonb_build_object('id',e.id,'case_id',cid,'revision',c.revision,'grade',c.grade,'route',c.route_code,
   'name',coalesce(nullif(snap->>'name',''),'Applicant'),'state',e.state,
   'records',nimena_v3_config.sponsor_records(snap),
   'messages',(select coalesce(jsonb_agg(jsonb_build_object('direction',case when v.actor_id=u then 'Sponsor' else 'Applicant' end,'message',v.public_message,'date',v.recorded_at) order by v.id),'[]') from nimena_v3_config.professional_endorsement_events v where v.request_id=e.id and v.public_message is not null));
  end if;
  if (p->>'revision')::int is distinct from c.revision or (p->>'id')::uuid is distinct from e.id then raise exception 'Stale endorsement';end if;
  outcome:=p->>'outcome';att:=p->'attestation';msg:=null;
  if outcome is null or outcome not in ('endorsed','clarification_required','declined','withdrawn') or
   (e.state='endorsed' and outcome<>'withdrawn') or (e.state<>'endorsed' and outcome='withdrawn') then raise exception 'Invalid response';end if;
  if jsonb_typeof(att) is distinct from 'object' or octet_length(att::text)>20000 or
   coalesce(length(btrim(att->>'comments')),0) not between 3 and 2000 then raise exception 'Response comments required';end if;
  if outcome='endorsed' then
   if not att @> '{"reviewed_version":true,"supports":true,"conflict_free":true,"knows_work_character":true,"fit_and_proper":true,"information_accurate":true}'::jsonb then raise exception 'All explicit attestations required';end if;
   foreach k in array array['relationship','acquaintance','capacity','professional_basis','character_competence','discrepancies'] loop
    if jsonb_typeof(att->k) is distinct from 'string' or coalesce(length(btrim(att->>k)),0) not between 1 and 2000 then raise exception 'Incomplete KYC';end if;
   end loop;
  elsif outcome='clarification_required' then
   msg:=btrim(att->>'clarification');if coalesce(length(msg),0) not between 3 and 2000 then raise exception 'Clarification required';end if;
  end if;
  select * into strict member_row from nimena_v2.directory where person_id=e.person_id and user_id=u;
  update nimena_v3_config.professional_endorsements set state=outcome,responded_at=now() where id=e.id;
  insert into nimena_v3_config.professional_endorsement_events(request_id,actor_id,action,public_message,details)
   values(e.id,u,outcome,msg,jsonb_build_object('attestation',att,'revision',c.revision,'authentication','aal2','membership_number',member_row.membership_number,'grade',member_row.grade,'fellowship_source',member_row.fellowship_source,'financial_valid_until',member_row.financial_valid_until,'fellowship_verified_until',member_row.fellowship_verified_until,'verification_reference',member_row.verification_reference,'standing_checked_at',now()));
  insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'professional_sponsor_'||outcome,e.id);
  return jsonb_build_object('id',e.id,'state',outcome);
 end if;
 -- Reuse existing case access, reviewer assignment/body/MFA and correction checks.
 d:=nimena_v3_config.correction_dispatch('detail',jsonb_build_object('case_id',cid));
 if op='detail' then
  if c.grade not in ('corporate','fellow') then return d;end if;
  return d||jsonb_build_object('professional_sponsorship',jsonb_build_object(
   'clear',nimena_v3_config.professional_sponsorship_clear(cid),
   'editable',own and ar='applicant' and active,
   'eligible',case when own and ar='applicant' and active then (select coalesce(jsonb_agg(jsonb_build_object('id',sd.person_id,'name',sd.display_name,'number',sd.membership_number,'grade',sd.grade) order by sd.display_name),'[]') from nimena_v2.directory sd where nimena_v3_config.professional_sponsor_eligible(cid,sd.person_id,true)) else '[]'::jsonb end,
   'requests',(select coalesce(jsonb_agg(jsonb_build_object('id',pe.id,'person_id',pe.person_id,'slot',pe.slot,'revision',pe.case_revision,
    'name',sd.display_name,'state',pe.state,'eligible',nimena_v3_config.professional_sponsor_eligible(cid,pe.person_id,false),
    'messages',case when own then (select coalesce(jsonb_agg(jsonb_build_object('direction',case when v.actor_id=u then 'Applicant' else 'Sponsor' end,'message',v.public_message,'date',v.recorded_at) order by v.id),'[]') from nimena_v3_config.professional_endorsement_events v where v.request_id=pe.id and v.public_message is not null) else '[]'::jsonb end)
    order by pe.case_revision desc,pe.slot,pe.requested_at desc),'[]') from nimena_v3_config.professional_endorsements pe join nimena_v2.directory sd on sd.person_id=pe.person_id where pe.case_id=cid)));
 end if;
 if op in ('professional_finding','cm3') then
  if c.grade in ('corporate','fellow','honorary') and not nimena_v3_config.professional_sponsorship_clear(cid) then raise exception 'Required sponsorship or nomination gate not cleared';end if;
  return nimena_v3_config.correction_dispatch(op,p);
 end if;
 if ar<>'applicant' or not own or not active or c.grade not in ('corporate','fellow') or (p->>'revision')::int is distinct from c.revision then raise exception 'Current owned submitted application required';end if;
 if op='sponsor_select' then
  slot_no:=(p->>'slot')::int;
  if slot_no is null or slot_no not in (1,2) or not nimena_v3_config.professional_sponsor_eligible(cid,(p->>'person_id')::uuid,true) then raise exception 'Eligible sponsor required';end if;
  select * into strict member_row from nimena_v2.directory where person_id=(p->>'person_id')::uuid;
  if exists(select 1 from nimena_v3_config.professional_endorsements pe where pe.case_id=cid and pe.case_revision=c.revision and pe.sponsor_id=member_row.user_id and pe.state in ('requested','clarification_required','endorsed')) then raise exception 'Distinct sponsors required';end if;
  select * into e from nimena_v3_config.professional_endorsements pe where pe.case_id=cid and pe.case_revision=c.revision and pe.slot=slot_no and pe.state in ('requested','clarification_required','endorsed') for update;
  if found then
   if e.state='endorsed' and nimena_v3_config.professional_sponsor_eligible(cid,e.person_id,false) then raise exception 'Valid endorsement cannot be replaced';end if;
   update nimena_v3_config.professional_endorsements set state='replaced',responded_at=now() where id=e.id;
   insert into nimena_v3_config.professional_endorsement_events(request_id,actor_id,action) values(e.id,u,'replaced');
  end if;
  insert into nimena_v3_config.professional_endorsements(case_id,case_revision,person_id,sponsor_id,slot) values(cid,c.revision,member_row.person_id,member_row.user_id,slot_no) returning id into rid;
  insert into nimena_v3_config.professional_endorsement_events(request_id,actor_id,action) values(rid,u,'requested');
 elsif op='sponsor_clarify' then
  select * into e from nimena_v3_config.professional_endorsements pe where pe.id=(p->>'id')::uuid and pe.case_id=cid and pe.case_revision=c.revision and pe.state='clarification_required' for update;
  msg:=btrim(p->>'message');
  if not found or coalesce(length(msg),0) not between 3 and 2000 or not nimena_v3_config.professional_sponsor_eligible(cid,e.person_id,false) then raise exception 'Clarification unavailable';end if;
  insert into nimena_v3_config.professional_endorsement_events(request_id,actor_id,action,public_message) values(e.id,u,'applicant_reply',msg);
  update nimena_v3_config.professional_endorsements set state='requested' where id=e.id;rid:=e.id;
 else raise exception 'Unknown operation';end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,rid);
 return jsonb_build_object('id',rid);
end$$;
revoke all on function nimena_v3_config.professional_sponsor_eligible(uuid,uuid,boolean),nimena_v3_config.professional_sponsorship_clear(uuid),nimena_v3_config.professional_sponsor_dispatch(text,jsonb) from public,anon,authenticated,service_role;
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
 return nimena_v3_config.professional_sponsor_dispatch(op,p);
end$function$;
commit;
