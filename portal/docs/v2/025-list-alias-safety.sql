CREATE OR REPLACE FUNCTION nimena_v2.prepare_test_final_list(p_cases uuid[], p_conflict_free boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 if not exists(select 1 from nimena_v2.appointments a join nimena_v2.test_access t on t.user_id=a.user_id and t.enabled where a.office='council_chair' and a.authority='V2 controlled test appointment only; no institutional authority' and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now()) and a.user_id<>actor and not exists(select 1 from unnest(p_cases) pc(case_id) where not exists(select 1 from nimena_v2.assignments s where s.case_id=pc.case_id and s.office='council_chair' and s.user_id=a.user_id and s.revoked_at is null))) then raise exception 'No common assigned Chairman in Council';end if;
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
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.approve_test_list(p_list uuid, p_version integer, p_note text, p_conflict_free boolean)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 select li.case_id,li.case_version,'final_list',actor,'Controlled final-list test only; no institutional authority',jsonb_build_object('controlled_test',true,'list_id',l.id,'list_version',l.version) from nimena_v2.final_list_items li where li.list_id=l.id
 on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return n;
end $function$
;
notify pgrst,'reload schema';