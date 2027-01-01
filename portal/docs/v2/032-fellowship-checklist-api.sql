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
   if not nimena_v2.has_clearance(c.id,c.version,'intake') or not nimena_v2.has_clearance(c.id,c.version,'initial_finance') or not nimena_v2.has_clearance(c.id,c.version,'screening') then raise exception 'Intake, initial finance and screening clearance required'; end if;
   if not coalesce(nimena_v2.sponsorship_clear(c.id),false) then raise exception 'Sponsorship clearance required'; end if;
   if c.grade='honorary' and not nimena_v2.has_clearance(c.id,c.version,'nomination') then raise exception 'Nomination clearance required'; end if;
   if not (p_action in ('route','recommend','approve') and c.test_only and c.grade in ('student','graduate','associate','corporate','fellow') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5','F1') and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='screening' and revoked_at is null and details @> '{"controlled_test":true,"document_review":true}'::jsonb) and nimena_v2.test_evidence_complete(c.id,c.version) and (p_action='route' or exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null and details @> '{"controlled_test":true,"collective_record":true}'::jsonb))) then
   if not exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version) or exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and (scan_state<>'clean' or verified_at is null or sha256 is null)) then raise exception 'Evidence verification incomplete'; end if;
 end if;
   if p_action in ('recommend','approve') and not nimena_v2.has_clearance(c.id,c.version,'review_body') then raise exception 'Recorded collective recommendation required'; end if;
 end if;
 if c.test_only and c.grade in ('student','graduate','associate','corporate','fellow') and c.route in ('ST1','ST2','ST3','GM1','GM2','GM3','AM1','AM2','AM3','CM1','CM2','CM3','CM4','CM5','F1') and p_action in ('recommend','approve') then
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
CREATE OR REPLACE FUNCTION nimena_v2.fellow_test_checklist(p_case uuid, p_version integer)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare c nimena_v2.cases%rowtype; f jsonb; row jsonb; k text; pub_count integer; agm_count integer; corp integer; assoc integer; exp integer;
begin
 select * into c from nimena_v2.cases where id=p_case and version=p_version and grade='fellow' and route='F1' and test_only and discarded_at is null;
 if not found or not exists(select 1 from nimena_v2.directory d join public.user_roles r on r.user_id=d.user_id and r.role='member' and r.revoked_at is null where d.user_id=c.applicant_id and d.grade='corporate' and d.financial_valid_until>now() and nullif(btrim(d.verification_reference),'') is not null) then return false;end if;
 select snapshot->'fellowship_records' into f from nimena_v2.versions where case_id=c.id and version=c.version;
 if jsonb_typeof(f) is distinct from 'object' or f->>'track' is distinct from 'standard' then return false;end if;
 foreach k in array array['cv_education','cv_experience','cv_achievements','cv_service','institutional_contribution','professional_contribution','membership_history_reference','experience_reference','service_evidence_reference','contribution_evidence_reference'] loop
 if length(btrim(coalesce(f->>k,''))) not between 3 and 4000 then return false;end if;
 end loop;
 if coalesce(f->>'corporate_years','') !~ '^[0-9]{1,2}$' or coalesce(f->>'associate_years','') !~ '^[0-9]{1,2}$' or coalesce(f->>'postqualification_years','') !~ '^[0-9]{1,2}$' then return false;end if;
 corp:=(f->>'corporate_years')::integer;assoc:=(f->>'associate_years')::integer;exp:=(f->>'postqualification_years')::integer;
 if not (corp>=10 or (corp>=7 and assoc>=5)) or exp<15 then return false;end if;
 if jsonb_typeof(f->'publications') is distinct from 'array' or jsonb_typeof(f->'agms') is distinct from 'array' then return false;end if;
 if jsonb_array_length(f->'publications') not between 5 and 30 or jsonb_array_length(f->'agms') not between 5 and 30 then return false;end if;
 for row in select * from jsonb_array_elements(f->'publications') loop
 foreach k in array array['title','authors','outlet','date','evidence'] loop if length(btrim(coalesce(row->>k,''))) not between 3 and 500 then return false;end if;end loop;
 if row->>'date' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return false;end if;
 begin if (row->>'date')::date>current_date then return false;end if;exception when others then return false;end;
 end loop;
 for row in select * from jsonb_array_elements(f->'agms') loop
 foreach k in array array['event','date','evidence'] loop if length(btrim(coalesce(row->>k,''))) not between 3 and 500 then return false;end if;end loop;
 if row->>'date' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return false;end if;
 begin if (row->>'date')::date>current_date then return false;end if;exception when others then return false;end;
 end loop;
 select count(distinct regexp_replace(lower(btrim(x->>'title')),'[^a-z0-9]+','','g')) into pub_count from jsonb_array_elements(f->'publications') x;
 select count(distinct (x->>'date')::date) into agm_count from jsonb_array_elements(f->'agms') x;
 return pub_count>=5 and agm_count>=5;
end $function$
;
create function nimena_v2.save_fellowship_records(p_case uuid,p_version integer,p_records jsonb) returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; v nimena_v2.versions%rowtype; next_snapshot jsonb;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.initiator_id<>actor or c.applicant_id is distinct from actor or c.grade<>'fellow' or c.route<>'F1' or c.version<>p_version or c.stage<>'draft' or not c.test_only or c.discarded_at is not null then raise exception 'Owned Fellowship draft required';end if;
 if jsonb_typeof(p_records) is distinct from 'object' or octet_length(p_records::text)>65000 then raise exception 'Invalid Fellowship checklist';end if;
 select * into strict v from nimena_v2.versions where case_id=c.id and version=c.version and submitted_at is null;
 next_snapshot:=jsonb_set(v.snapshot,'{fellowship_records}',p_records,true);
 perform nimena_v2.save_draft(c.id,c.version,next_snapshot);
 return nimena_v2.fellow_test_checklist(c.id,c.version);
end $$;
create function nimena_v2.fellowship_status(p_case uuid,p_version integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor();
begin
 if not exists(select 1 from nimena_v2.cases where id=p_case and version=p_version and initiator_id=actor and applicant_id=actor and grade='fellow' and test_only and discarded_at is null) then raise exception 'Owned Fellowship application required';end if;
 return jsonb_build_object('ready',nimena_v2.fellow_test_checklist(p_case,p_version),'verified_current_corporate',exists(select 1 from nimena_v2.directory d join public.user_roles r on r.user_id=d.user_id and r.role='member' and r.revoked_at is null where d.user_id=actor and d.grade='corporate' and d.financial_valid_until>now() and nullif(btrim(d.verification_reference),'') is not null));
end $$;
create function public.v2_save_fellowship_records(p_case uuid,p_version integer,p_records jsonb) returns boolean language sql security invoker set search_path='' as $$ select nimena_v2.save_fellowship_records(p_case,p_version,p_records) $$;
create function public.v2_fellowship_status(p_case uuid,p_version integer) returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.fellowship_status(p_case,p_version) $$;
revoke all on function nimena_v2.save_fellowship_records(uuid,integer,jsonb),nimena_v2.fellowship_status(uuid,integer),public.v2_save_fellowship_records(uuid,integer,jsonb),public.v2_fellowship_status(uuid,integer) from public,anon,authenticated;
grant execute on function nimena_v2.save_fellowship_records(uuid,integer,jsonb),nimena_v2.fellowship_status(uuid,integer),public.v2_save_fellowship_records(uuid,integer,jsonb),public.v2_fellowship_status(uuid,integer) to authenticated;
notify pgrst,'reload schema';