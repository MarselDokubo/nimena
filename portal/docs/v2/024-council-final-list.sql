CREATE OR REPLACE FUNCTION nimena_v2.check_review_gates(p_case uuid, p_version integer)
 RETURNS void
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare c nimena_v2.cases%rowtype; k text;
begin
 select * into c from nimena_v2.cases where id=p_case;
 if not found or c.version<>p_version then raise exception 'Current case version required'; end if;
 foreach k in array array['intake','initial_finance','screening','review_body'] loop
   if not nimena_v2.has_clearance(c.id,c.version,k) then raise exception 'Missing current clearance: %',k; end if;
 end loop;
 if not coalesce(nimena_v2.sponsorship_clear(c.id),false) then raise exception 'Sponsorship hold'; end if;
 if c.grade='honorary' and not nimena_v2.has_clearance(c.id,c.version,'nomination') then raise exception 'Nomination hold'; end if;
 if not (c.test_only and c.grade in ('student','graduate','associate') and nimena_v2.test_evidence_complete(c.id,c.version) and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='screening' and revoked_at is null and details @> '{"controlled_test":true,"document_review":true}'::jsonb) and exists(select 1 from nimena_v2.clearances where case_id=c.id and version=c.version and kind='review_body' and revoked_at is null and details @> '{"controlled_test":true,"collective_record":true}'::jsonb)) then
 if not exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version) or exists(select 1 from nimena_v2.evidence where case_id=c.id and version=c.version and (scan_state<>'clean' or verified_at is null or sha256 is null)) then raise exception 'Evidence verification incomplete'; end if;
 end if;
 if not exists(select 1 from nimena_v2.events where case_id=c.id and version=c.version and office='national_chair' and action='approve' and to_stage='council') then raise exception 'National Chairman approval missing'; end if;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.assign_test_next_office(p_case uuid, p_target text, p_actor uuid)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare office_name text; c nimena_v2.cases%rowtype;
begin
 office_name:=case p_target when 'committee_chair' then 'committee_chair' when 'national_chair' then 'national_chair' when 'council' then 'council' when 'final_list' then 'council_chair' when 'conditions' then 'finance' else null end;
 if office_name is null then raise exception 'Unsupported test handoff';end if;
 select * into strict c from nimena_v2.cases where id=p_case and test_only;
 insert into nimena_v2.assignments(case_id,office,user_id)
 select c.id,a.office,a.user_id from nimena_v2.appointments a join auth.users u on u.id=a.user_id join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled
 where a.office=office_name and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and a.user_id<>p_actor and a.user_id<>c.initiator_id and a.user_id is distinct from c.applicant_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=a.user_id) and not exists(select 1 from nimena_v2.events e where e.case_id=c.id and e.version=c.version and e.actor_id=a.user_id and (e.action in ('record_collective_test','recommend','approve','approve_final_list') or (e.office='council' and e.action in ('approved','approved_with_conditions'))))
 on conflict(case_id,office,user_id) do nothing;
 if not exists(select 1 from nimena_v2.assignments s join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office join nimena_v2.test_access t on t.user_id=s.user_id and t.enabled join auth.users u on u.id=s.user_id where s.case_id=c.id and s.office=office_name and s.revoked_at is null and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and s.user_id<>p_actor and s.user_id<>c.initiator_id and s.user_id is distinct from c.applicant_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=s.user_id) and not exists(select 1 from nimena_v2.events e where e.case_id=c.id and e.version=c.version and e.actor_id=s.user_id and (e.action in ('record_collective_test','recommend','approve','approve_final_list') or (e.office='council' and e.action in ('approved','approved_with_conditions'))))) then raise exception 'No eligible separate test approver for %',office_name;end if;
end $function$
;
create function nimena_v2.record_test_council(p_case uuid,p_version integer,p_record jsonb,p_conflict_free boolean) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; dt date; k text; outcome text; conditions text; n integer; f integer; against integer; abst integer; rec integer;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'council' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate') or not nimena_v2.can_review_case(p_case,p_version,'council') or p_conflict_free is distinct from true or not exists(select 1 from nimena_v2.appointments a where a.user_id=actor and a.office='council' and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now())) then raise exception 'Assigned Council controlled test review required';end if;
 if exists(select 1 from nimena_v2.events e where e.case_id=c.id and e.version=c.version and e.actor_id=actor and e.action in ('record_collective_test','recommend','approve')) then raise exception 'Separate Council recording officer required';end if;
 perform nimena_v2.check_review_gates(c.id,c.version);
 if jsonb_typeof(p_record) is distinct from 'object' or not p_record @> '{"quorum_confirmed":true,"participation_confirmed":true,"test_only_confirmed":true}'::jsonb then raise exception 'Collective Council test governance confirmations required';end if;
 foreach k in array array['meeting_reference','resolution_reference','evidence_reference','governance_reference','note'] loop
 if length(btrim(coalesce(p_record->>k,''))) not between 3 and (case when k='note' then 2000 else 300 end) then raise exception 'Missing Council record field: %',k;end if;
 end loop;
 dt:=(p_record->>'meeting_date')::date; if dt is null or dt>current_date then raise exception 'Invalid meeting date';end if;
 n:=(p_record->>'participants')::integer;f:=(p_record->>'votes_for')::integer;against:=(p_record->>'votes_against')::integer;abst:=(p_record->>'abstentions')::integer;rec:=(p_record->>'recusals')::integer;
 if n is null or f is null or against is null or abst is null or rec is null or n not between 2 and 10000 or least(f,against,abst,rec)<0 or f+against+abst+rec<>n or f=0 then raise exception 'Invalid Council participation record';end if;
 outcome:=p_record->>'outcome';conditions:=btrim(coalesce(p_record->>'conditions',''));
 if outcome is null or outcome not in ('approved','approved_with_conditions','deferred','clarification','declined') or length(conditions)>2000 or (outcome='approved_with_conditions' and length(conditions)<3) then raise exception 'Invalid Council outcome or conditions';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'council',actor,'Controlled Council meeting exercise only; no institutional authority',jsonb_build_object('controlled_test',true,'meeting_reference',btrim(p_record->>'meeting_reference'),'resolution_reference',btrim(p_record->>'resolution_reference'),'meeting_date',dt::text,'outcome',outcome,'conditions',conditions,'quorum_verified',true,'participation_verified',true,'conflicts_checked',true,'minutes_reference',p_record->>'evidence_reference','governance_reference',p_record->>'governance_reference','participants',n,'votes_for',f,'votes_against',against,'abstentions',abst,'recusals',rec))
 on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.record_council_decision(c.id,c.version,btrim(p_record->>'meeting_reference'),btrim(p_record->>'resolution_reference'),dt,outcome,conditions,p_record->>'note',true);
end $$;
create function nimena_v2.prepare_test_final_list(p_cases uuid[],p_conflict_free boolean) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); cid uuid; c nimena_v2.cases%rowtype; d nimena_v2.council_decisions%rowtype; n uuid; content jsonb:='[]'::jsonb; name text;
begin
 if p_conflict_free is distinct from true or coalesce(cardinality(p_cases),0) not between 1 and 100 or cardinality(p_cases)<>(select count(distinct x) from unnest(p_cases) x) then raise exception 'Select unique cases and confirm no conflict';end if;
 perform nimena_v2.require_office('council');
 for cid in select x from unnest(p_cases) x order by x loop
 select * into c from nimena_v2.cases where id=cid for update;
 if not found or c.stage<>'final_list' or not c.test_only or c.grade not in ('student','graduate','associate') or not nimena_v2.can_review_case(c.id,c.version,'council') then raise exception 'Current assigned Council-approved case required';end if;
 if exists(select 1 from nimena_v2.final_list_items where case_id=c.id and case_version=c.version) then raise exception 'Case already on final list';end if;
 perform nimena_v2.check_review_gates(c.id,c.version);
 select * into d from nimena_v2.council_decisions where case_id=c.id and version=c.version and outcome in ('approved','approved_with_conditions') and governance_evidence @> '{"controlled_test":true}'::jsonb order by recorded_at desc,id desc limit 1;
 if not found or not nimena_v2.has_clearance(c.id,c.version,'council') then raise exception 'Current controlled Council approval required';end if;
 select snapshot->>'full_name' into name from nimena_v2.versions where case_id=c.id and version=c.version;
 if nullif(btrim(name),'') is null then raise exception 'Applicant name required';end if;
 perform nimena_v2.assign_test_next_office(c.id,'final_list',actor);
 content:=content||jsonb_build_array(jsonb_build_object('case_id',c.id,'case_version',c.version,'decision_id',d.id,'grade',c.grade,'route',c.route,'name',name));
 end loop;
 -- A single current Chairman must have an assignment for every case in the list.
 if not exists(select 1 from nimena_v2.appointments a join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled where a.office='council_chair' and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and a.user_id<>actor and not exists(select 1 from unnest(p_cases) cid where not exists(select 1 from nimena_v2.assignments s where s.case_id=cid and s.office='council_chair' and s.user_id=a.user_id and s.revoked_at is null))) then raise exception 'No common assigned Chairman in Council';end if;
 insert into nimena_v2.final_lists(reference,content) values('TEST-LIST-'||upper(replace(gen_random_uuid()::text,'-','')),content) returning id into n;
 insert into nimena_v2.final_list_items(list_id,case_id,case_version,decision_id,approved_grade,approved_route,applicant_name)
 select n,(x->>'case_id')::uuid,(x->>'case_version')::integer,(x->>'decision_id')::uuid,x->>'grade',x->>'route',x->>'name' from jsonb_array_elements(content) x;
 -- Council decision had already changed stage; create dedicated notification events for the newly prepared list.
 for cid in select x from unnest(p_cases) x order by x loop
 select * into strict c from nimena_v2.cases where id=cid;
 with ev as (insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'council','prepare_test_final_list','final_list','final_list','Controlled final list prepared for separate approval.',jsonb_build_object('list_id',n,'test_only',true)) returning id)
 insert into nimena_v2.outbox(event_id,recipient_id,kind) select ev.id,s.user_id,'action_required' from ev cross join nimena_v2.assignments s join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office join nimena_v2.test_access t on t.user_id=s.user_id and t.enabled where s.case_id=cid and s.office='council_chair' and s.revoked_at is null and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) on conflict do nothing;
 end loop;
 return n;
end $$;
create function nimena_v2.approve_test_list(p_list uuid,p_version integer,p_note text,p_conflict_free boolean) returns integer language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); l nimena_v2.final_lists%rowtype; i record; n integer;
begin
 perform nimena_v2.require_office('council_chair');
 select * into l from nimena_v2.final_lists where id=p_list for update;
 if not found or l.version<>p_version or l.approved_at is not null or l.reference not like 'TEST-LIST-%' or p_conflict_free is distinct from true then raise exception 'Current controlled test list required';end if;
 for i in select * from nimena_v2.final_list_items where list_id=l.id order by case_id loop
 if not nimena_v2.can_review_case(i.case_id,i.case_version,'council_chair') or exists(select 1 from nimena_v2.events e where e.case_id=i.case_id and e.version=i.case_version and e.actor_id=actor and (e.action in ('record_collective_test','recommend','approve') or e.office='council')) then raise exception 'Separate assigned Chairman in Council required';end if;
 perform nimena_v2.assign_test_next_office(i.case_id,'conditions',actor);
 end loop;
 n:=nimena_v2.approve_final_list(p_list,p_version,p_note,p_conflict_free);
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details)
 select i.case_id,i.case_version,'final_list',actor,'Controlled final-list test only; no institutional authority',jsonb_build_object('controlled_test',true,'list_id',l.id,'list_version',l.version) from nimena_v2.final_list_items i where i.list_id=l.id
 on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return n;
end $$;
CREATE OR REPLACE FUNCTION nimena_v2.review_detail(p_case uuid, p_version integer, p_office text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); result jsonb;
begin
 if p_office is null or not nimena_v2.can_review_case(p_case,p_version,p_office) then raise exception 'Authorized assigned reviewer with MFA required'; end if;
 select jsonb_build_object('id',c.id,'reference',c.reference,'grade',c.grade,'route',c.route,'stage',c.stage,'version',c.version,'submitted_at',v.submitted_at,'declaration',v.declaration,'email',u.email,'snapshot',v.snapshot,
 'evidence',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'category',e.category,'name',split_part(e.object_path,'/',4),'scan_state',e.scan_state,'verified_at',e.verified_at,'test_assessment',(select jsonb_build_object('outcome',a.outcome,'note',a.note,'assessed_at',a.assessed_at) from nimena_v2.test_document_assessments a where a.evidence_id=e.id)) order by e.category,e.id) from nimena_v2.evidence e where e.case_id=c.id and e.version=c.version),'[]'::jsonb),
 'collective_record',(select jsonb_build_object('meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'meeting_date',r.meeting_date,'evidence_reference',r.evidence_reference,'governance_reference',r.governance_reference,'participants',r.participants,'votes_for',r.votes_for,'votes_against',r.votes_against,'abstentions',r.abstentions,'recusals',r.recusals,'outcome',r.outcome,'conditions',r.conditions,'note',r.note,'recorded_at',r.recorded_at) from nimena_v2.collective_test_records r where r.case_id=c.id and r.version=c.version order by r.recorded_at desc,r.id desc limit 1),'council_record',(select jsonb_build_object('meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'meeting_date',r.meeting_date,'outcome',r.outcome,'conditions',r.conditions,'recorded_at',r.recorded_at) from nimena_v2.council_decisions r where r.case_id=c.id and r.version=c.version order by r.recorded_at desc,r.id desc limit 1),'final_list',(select jsonb_build_object('id',l.id,'reference',l.reference,'version',l.version,'approved_at',l.approved_at,'content_digest',l.content_digest,'items',(select jsonb_agg(jsonb_build_object('reference',cc.reference,'name',i.applicant_name,'grade',i.approved_grade,'route',i.approved_route,'resolution_reference',cd.resolution_reference,'conditions',cd.conditions) order by cc.reference) from nimena_v2.final_list_items i join nimena_v2.cases cc on cc.id=i.case_id join nimena_v2.council_decisions cd on cd.id=i.decision_id where i.list_id=l.id)) from nimena_v2.final_lists l join nimena_v2.final_list_items ii on ii.list_id=l.id where ii.case_id=c.id and ii.case_version=c.version and p_office in ('council','council_chair') and not exists(select 1 from nimena_v2.final_list_items i where i.list_id=l.id and not nimena_v2.can_review_case(i.case_id,i.case_version,p_office)) order by l.version desc limit 1),'test_screening_ready',nimena_v2.test_evidence_complete(c.id,c.version),'history',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'office',x.office,'action',x.action,'stage',x.to_stage,'note',x.note,'created_at',x.created_at) order by x.id) from nimena_v2.events x where x.case_id=c.id),'[]'::jsonb)) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version left join auth.users u on u.id=c.applicant_id where c.id=p_case;
 return result;
end $function$
;
create function public.v2_record_test_council(p_case uuid,p_version integer,p_record jsonb,p_conflict_free boolean) returns uuid language sql security invoker set search_path='' as $$ select nimena_v2.record_test_council(p_case,p_version,p_record,p_conflict_free) $$;
create function public.v2_prepare_test_final_list(p_cases uuid[],p_conflict_free boolean) returns uuid language sql security invoker set search_path='' as $$ select nimena_v2.prepare_test_final_list(p_cases,p_conflict_free) $$;
create function public.v2_approve_test_list(p_list uuid,p_version integer,p_note text,p_conflict_free boolean) returns integer language sql security invoker set search_path='' as $$ select nimena_v2.approve_test_list(p_list,p_version,p_note,p_conflict_free) $$;
revoke all on function nimena_v2.record_test_council(uuid,integer,jsonb,boolean),nimena_v2.prepare_test_final_list(uuid[],boolean),nimena_v2.approve_test_list(uuid,integer,text,boolean),public.v2_record_test_council(uuid,integer,jsonb,boolean),public.v2_prepare_test_final_list(uuid[],boolean),public.v2_approve_test_list(uuid,integer,text,boolean) from public,anon,authenticated;
grant execute on function nimena_v2.record_test_council(uuid,integer,jsonb,boolean),nimena_v2.prepare_test_final_list(uuid[],boolean),nimena_v2.approve_test_list(uuid,integer,text,boolean),public.v2_record_test_council(uuid,integer,jsonb,boolean),public.v2_prepare_test_final_list(uuid[],boolean),public.v2_approve_test_list(uuid,integer,text,boolean) to authenticated;
notify pgrst,'reload schema';