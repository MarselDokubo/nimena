-- Staged 024: Honorary individual nomination, separate from ordinary Fellow sponsorship.
-- Source: approved workflow guide nomination rule + Addendum 7.4. No member roles or conferral granted.
begin;
insert into nimena_v3_config.route_fields(rule_version,route_code,field_key,label,required,position)
values ('AGM-2026-12-12-v1','individual','nominee_email','Nominee authorised email address',true,20),
('AGM-2026-12-12-v1','council','nominee_email','Nominee authorised email address',true,20);
update nimena_v3_config.route_fields set label='Nominee full name' where route_code in ('individual','council') and field_key='nominee';
update nimena_v3_config.route_fields set required=false,label=case field_key when 'nominators' then 'Proposed nominators (optional context)' else 'Endorsement context (optional; authenticated records follow submission)' end where route_code='individual' and field_key in ('nominators','endorsements');
create table nimena_v3_config.honorary_endorsements(
 id uuid primary key default gen_random_uuid(),case_id uuid not null,case_revision integer not null,
 person_id uuid not null references nimena_v2.directory(person_id),nominator_id uuid not null references auth.users(id),
 slot integer not null check(slot in (1,2)),
 state text not null default 'requested' check(state in ('requested','endorsed','declined','withdrawn','replaced')),
 requested_at timestamptz not null default now(),responded_at timestamptz,
 foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create unique index v3_honorary_current_slot on nimena_v3_config.honorary_endorsements(case_id,case_revision,slot) where state in ('requested','endorsed');
create unique index v3_honorary_current_person on nimena_v3_config.honorary_endorsements(case_id,case_revision,nominator_id) where state in ('requested','endorsed');
create table nimena_v3_config.honorary_endorsement_events(
 id uuid primary key default gen_random_uuid(),request_id uuid not null references nimena_v3_config.honorary_endorsements(id),
 actor_id uuid not null references auth.users(id),action text not null,record jsonb not null,recorded_at timestamptz not null default now());
alter table nimena_v3_config.honorary_endorsements enable row level security;
alter table nimena_v3_config.honorary_endorsement_events enable row level security;
revoke all on nimena_v3_config.honorary_endorsements,nimena_v3_config.honorary_endorsement_events from public,anon,authenticated,service_role;
create function nimena_v3_config.honorary_directory_eligible(p_person uuid,p_new boolean) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v2.directory d join nimena_v3_config.actors a on a.user_id=d.user_id and a.enabled and a.role in ('nominator','sponsor')
 join nimena_v3_config.dual_test_identities x on x.user_id=d.user_id and x.allowed_role=a.role
 join nimena_v2.test_access t on t.user_id=d.user_id and t.enabled
 join auth.users u on u.id=d.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now())
 where d.person_id=p_person and (not p_new or d.available) and d.financial_valid_until>now()
 and d.fellowship_source in ('NIMENA','NSE') and d.fellowship_verified_until>now()
 and coalesce(length(btrim(d.verification_reference)),0)>0 and coalesce(length(btrim(d.membership_number)),0)>0
 and not exists(select 1 from nimena_v3_config.directory_holds h where h.person_id=d.person_id and h.active)
 and exists(select 1 from public.user_roles r where r.user_id=d.user_id and r.role='member' and r.revoked_at is null));
$$;
create function nimena_v3_config.honorary_person_matches(p_case uuid,p_person uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.intake_cases c join nimena_v2.directory d on d.person_id=p_person join auth.users u on u.id=d.user_id
 where c.id=p_case and (lower(btrim(c.payload->>'nominee_email'))=lower(u.email) or lower(regexp_replace(btrim(c.payload->>'nominee'),'[[:space:]]+',' ','g'))=lower(regexp_replace(btrim(d.display_name),'[[:space:]]+',' ','g'))));
$$;
create function nimena_v3_config.honorary_nonmember_email(p_case uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.intake_cases c where c.id=p_case and c.payload->>'nominee_email' ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
 and not exists(select 1 from auth.users u where lower(u.email)=lower(btrim(c.payload->>'nominee_email')) and (exists(select 1 from public.user_roles r where r.user_id=u.id and r.role='member' and r.revoked_at is null)
 or exists(select 1 from nimena_v2.register r where r.user_id=u.id) or exists(select 1 from nimena_v3_config.test_register r where r.user_id=u.id))));
$$;
create or replace function nimena_v3_config.nomination_clear(p_case uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.intake_cases c join nimena_v3_config.nomination_verifications v on v.case_id=c.id and v.case_revision=c.revision
 where c.id=p_case and c.grade='honorary' and c.state='test_ready' and nimena_v3_config.honorary_nonmember_email(c.id)
 and v.record @> '{"nonmember_checked":true,"package_checked":true,"identity_checked":true,"nominators_not_nominee":true,"conflict_free":true}'::jsonb
 and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing'))
 and (case c.route_code when 'council' then v.record @> '{"collective_motion_checked":true}'::jsonb
 when 'individual' then (select count(distinct e.nominator_id)=2 and count(distinct e.slot)=2 and bool_or(e.nominator_id=c.owner_id)
 from nimena_v3_config.honorary_endorsements e join nimena_v2.directory d on d.person_id=e.person_id and d.user_id=e.nominator_id
 where e.case_id=c.id and e.case_revision=c.revision and e.state='endorsed' and nimena_v3_config.honorary_directory_eligible(e.person_id,false)
 and not nimena_v3_config.honorary_person_matches(c.id,e.person_id)
 and exists(select 1 from nimena_v3_config.honorary_endorsement_events h where h.request_id=e.id and h.actor_id=e.nominator_id and h.action='endorsed'
 and h.record->'attestation' @> '{"reviewed_version":true,"supports":true,"conflict_free":true,"knows_work_character":true,"fit_and_proper":true,"information_accurate":true,"not_nominee":true}'::jsonb))
 else false end));
$$;
create or replace function nimena_v3_config.institutional_can(p_case uuid,p_user uuid,p_office text) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.institutional_assignments a join nimena_v3_config.intake_cases c on c.id=a.case_id
 where a.case_id=p_case and a.user_id=p_user and a.office=p_office and a.enabled and c.owner_id<>p_user and nimena_v3_config.office_current(p_user,p_office)
 and not exists(select 1 from nimena_v3_config.professional_endorsements e where e.case_id=c.id and e.case_revision=c.revision and e.sponsor_id=p_user)
 and not exists(select 1 from nimena_v3_config.honorary_endorsements e where e.case_id=c.id and e.case_revision=c.revision and e.nominator_id=p_user));
$$;
create function nimena_v3_config.honorary_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();ar text;em text;c nimena_v3_config.intake_cases%rowtype;d jsonb;e nimena_v3_config.honorary_endorsements%rowtype;
 directory_row nimena_v2.directory%rowtype;eid uuid;slot_no integer;rec jsonb;outcome text;why text;current_ok boolean;email_input text;
begin
 select a.role,lower(x.email) into ar,em from nimena_v3_config.actors a join auth.users x on x.id=a.user_id
 where a.user_id=u and a.enabled and x.email_confirmed_at is not null and not coalesce(x.is_anonymous,false) and (x.banned_until is null or x.banned_until<now());
 if ar is null then raise exception 'Verified actor required';end if;
 if op='create' then
  if p->>'grade'='honorary' and p->>'route'='individual' and (ar<>'nominator' or auth.jwt()->>'aal' is distinct from 'aal2'
  or not exists(select 1 from nimena_v2.directory v where v.user_id=u and nimena_v3_config.honorary_directory_eligible(v.person_id,false))) then raise exception 'Eligible verified NIMENA-member Fellow nominator required';end if;
  return nimena_v3_config.grade_classification_dispatch(op,p);
 end if;
 if op='honorary_queue' then
  if ar not in ('nominator','sponsor') or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Nominator MFA required';end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',h.id,'case_id',q.id,'revision',q.revision,'name',q.payload->>'nominee','state',h.state) order by h.requested_at desc)
  from nimena_v3_config.honorary_endorsements h join nimena_v3_config.intake_cases q on q.id=h.case_id and q.revision=h.case_revision
  where h.nominator_id=u and h.state in ('requested','endorsed') and q.state='test_ready' and nimena_v3_config.honorary_directory_eligible(h.person_id,false)
  and not nimena_v3_config.honorary_person_matches(q.id,h.person_id)
  and not exists(select 1 from nimena_v3_config.correction_requests z where z.case_id=q.id and z.state in ('requested','editing'))),'[]'::jsonb);
 end if;
 if op not in ('save','ready','detail','institutional_detail','institutional_action','honorary_select','honorary_detail','honorary_respond','evidence_review','professional_finding','request_correction') then return nimena_v3_config.grade_classification_dispatch(op,p);end if;
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if not found then raise exception 'Case unavailable';end if;
 if c.grade<>'honorary' then return nimena_v3_config.grade_classification_dispatch(op,p);end if;
 current_ok:=c.state='test_ready' and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing'));
 if op in ('save','ready') then
  if op='ready' then
   email_input:=lower(btrim(coalesce(p->'payload'->>'nominee_email','')));
   if email_input!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or length(email_input)>254 or email_input=em then raise exception 'Independent nominee email required';end if;
   if c.route_code='individual' and (ar<>'nominator' or auth.jwt()->>'aal' is distinct from 'aal2' or not exists(select 1 from nimena_v2.directory x where x.user_id=u and nimena_v3_config.honorary_directory_eligible(x.person_id,false) and lower(regexp_replace(btrim(x.display_name),'[[:space:]]+',' ','g'))<>lower(regexp_replace(btrim(p->'payload'->>'nominee'),'[[:space:]]+',' ','g')))) then raise exception 'Eligible independent nominator required';end if;
  end if;
  return nimena_v3_config.grade_classification_dispatch(op,p);
 end if;
 if op in ('evidence_review','professional_finding','request_correction') and exists(select 1 from nimena_v3_config.honorary_endorsements h where h.case_id=c.id and h.case_revision=c.revision and h.nominator_id=u) then raise exception 'Nominator cannot assess own nomination';end if;
 if op='detail' then
  d:=nimena_v3_config.grade_classification_dispatch(op,p);
  if c.route_code<>'individual' or c.owner_id<>u then return d;end if;
  return d||jsonb_build_object('honorary_nominators',jsonb_build_object('clear',nimena_v3_config.nomination_clear(c.id),'editable',current_ok and ar='nominator' and auth.jwt()->>'aal'='aal2',
   'eligible',(select coalesce(jsonb_agg(jsonb_build_object('id',x.person_id,'name',x.display_name,'number',x.membership_number,'grade',x.grade) order by x.display_name),'[]') from nimena_v2.directory x where (x.user_id=u or x.available) and nimena_v3_config.honorary_directory_eligible(x.person_id,x.user_id<>u) and not nimena_v3_config.honorary_person_matches(c.id,x.person_id)),
   'requests',(select coalesce(jsonb_agg(jsonb_build_object('id',h.id,'slot',h.slot,'person_id',h.person_id,'name',x.display_name,'self',h.nominator_id=u,'state',h.state,'revision',h.case_revision,'eligible',nimena_v3_config.honorary_directory_eligible(h.person_id,false)) order by h.case_revision desc,h.slot,h.requested_at desc),'[]') from nimena_v3_config.honorary_endorsements h join nimena_v2.directory x on x.person_id=h.person_id where h.case_id=c.id)));
 end if;
 if op='institutional_action' and p->>'action'='verify_nomination' then
  if not current_ok or p->>'office' is distinct from 'secretariat' or auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v3_config.institutional_can(c.id,u,'secretariat') or (p->>'revision')::int is distinct from c.revision or nimena_v3_config.institutional_stage(c.id,c.revision)<>'screening' or p->>'conflict_free' is distinct from 'yes' or not nimena_v3_config.honorary_nonmember_email(c.id) then raise exception 'Independent current nomination screening required';end if;
  rec:=p->'record';
  if jsonb_typeof(rec) is distinct from 'object' or not rec @> '{"nonmember_checked":true,"package_checked":true,"identity_checked":true,"nominators_not_nominee":true,"conflict_free":true}'::jsonb
  or (c.route_code='council' and not rec @> '{"collective_motion_checked":true}'::jsonb) then raise exception 'Independent identity, package, non-membership and authority checks required';end if;
  if length(btrim(coalesce(rec->>'reason',''))) not between 3 and 2000 or length(btrim(coalesce(rec->>'authority_reference',''))) not between 3 and 2000
  or length(btrim(coalesce(rec->>'register_reference',''))) not between 3 and 2000 or length(btrim(coalesce(rec->>'identity_reference',''))) not between 3 and 2000
  or length(btrim(coalesce(rec->>'contribution_reference',''))) not between 3 and 2000 or (c.route_code='council' and length(btrim(coalesce(rec->>'motion_reference',''))) not between 3 and 2000) then raise exception 'Verified references and reasons required';end if;
  insert into nimena_v3_config.nomination_verifications(case_id,case_revision,actor_id,record) values(c.id,c.revision,u,rec) returning id into eid;
  insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'verify_nomination',eid);return jsonb_build_object('id',eid);
 end if;
 if op not in ('honorary_select','honorary_detail','honorary_respond') then return nimena_v3_config.grade_classification_dispatch(op,p);end if;
 if c.route_code<>'individual' or not current_ok or auth.jwt()->>'aal' is distinct from 'aal2' or ar not in ('nominator','sponsor') then raise exception 'Current authenticated individual nomination required';end if;
 if op='honorary_select' then
  if c.owner_id<>u or ar<>'nominator' or (p->>'revision')::int is distinct from c.revision or nimena_v3_config.institutional_stage(c.id,c.revision)<>'screening' then raise exception 'Current initiating nominator required';end if;
  slot_no:=(p->>'slot')::int;
  select * into directory_row from nimena_v2.directory where person_id=(p->>'person_id')::uuid;
  if not found or slot_no not in (1,2) or (slot_no=1 and directory_row.user_id<>u) or (slot_no=2 and directory_row.user_id=u) or not nimena_v3_config.honorary_directory_eligible(directory_row.person_id,slot_no=2) or nimena_v3_config.honorary_person_matches(c.id,directory_row.person_id) then raise exception 'Distinct eligible nominators required';end if;
  select * into e from nimena_v3_config.honorary_endorsements h where h.case_id=c.id and h.case_revision=c.revision and h.slot=slot_no and h.state in ('requested','endorsed') for update;
  if found then
   if e.state='endorsed' and nimena_v3_config.honorary_directory_eligible(e.person_id,false) then raise exception 'Current endorsement cannot be replaced';end if;
   update nimena_v3_config.honorary_endorsements set state='replaced',responded_at=now() where id=e.id;
   insert into nimena_v3_config.honorary_endorsement_events(request_id,actor_id,action,record) values(e.id,u,'replaced','{}');
  end if;
  insert into nimena_v3_config.honorary_endorsements(case_id,case_revision,person_id,nominator_id,slot) values(c.id,c.revision,directory_row.person_id,directory_row.user_id,slot_no) returning id into eid;
  insert into nimena_v3_config.honorary_endorsement_events(request_id,actor_id,action,record) values(eid,u,'requested','{}');
 else
  select h.* into e from nimena_v3_config.honorary_endorsements h join nimena_v2.directory x on x.person_id=h.person_id and x.user_id=h.nominator_id
  where h.case_id=c.id and h.case_revision=c.revision and h.nominator_id=u and h.state in ('requested','endorsed') for update of h;
  if not found or not nimena_v3_config.honorary_directory_eligible(e.person_id,false) or nimena_v3_config.honorary_person_matches(c.id,e.person_id) then raise exception 'Independent assigned nominator required';end if;
  if op='honorary_detail' then
   return jsonb_build_object('id',e.id,'case_id',c.id,'revision',c.revision,'state',e.state,'name',c.payload->>'nominee','grounds',c.payload->>'grounds','contribution',c.payload->>'evidence','integrity',c.payload->>'integrity');
  end if;
  if (p->>'revision')::int is distinct from c.revision or (p->>'id')::uuid is distinct from e.id then raise exception 'Stale endorsement';end if;
  outcome:=p->>'outcome';rec:=p->'attestation';
  if outcome not in ('endorsed','declined','withdrawn') or (e.state='endorsed' and outcome<>'withdrawn') or (e.state='requested' and outcome='withdrawn') or jsonb_typeof(rec) is distinct from 'object' or octet_length(rec::text)>20000 then raise exception 'Invalid response';end if;
  why:=btrim(coalesce(rec->>'reason',''));if length(why) not between 3 and 2000 then raise exception 'Reason required';end if;
  if outcome='endorsed' and (not rec @> '{"reviewed_version":true,"supports":true,"conflict_free":true,"knows_work_character":true,"fit_and_proper":true,"information_accurate":true,"not_nominee":true}'::jsonb or length(btrim(coalesce(rec->>'relationship',''))) not between 3 and 2000 or length(btrim(coalesce(rec->>'professional_basis',''))) not between 3 and 2000) then raise exception 'Complete authenticated nomination attestation required';end if;
  select * into directory_row from nimena_v2.directory where person_id=e.person_id and user_id=u;
  update nimena_v3_config.honorary_endorsements set state=outcome,responded_at=now() where id=e.id;
  insert into nimena_v3_config.honorary_endorsement_events(request_id,actor_id,action,record) values(e.id,u,outcome,jsonb_build_object('attestation',rec,'revision',c.revision,'authentication','aal2','number',directory_row.membership_number,'fellowship_source',directory_row.fellowship_source,'financial_valid_until',directory_row.financial_valid_until,'fellowship_verified_until',directory_row.fellowship_verified_until,'verification_reference',directory_row.verification_reference));
  eid:=e.id;
 end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,eid);
 return jsonb_build_object('id',eid);
end$$;
revoke all on function nimena_v3_config.honorary_directory_eligible(uuid,boolean),nimena_v3_config.honorary_person_matches(uuid,uuid),nimena_v3_config.honorary_nonmember_email(uuid),nimena_v3_config.honorary_dispatch(text,jsonb) from public,anon,authenticated,service_role;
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
 return nimena_v3_config.honorary_dispatch(op,p);
end$function$;
commit;
