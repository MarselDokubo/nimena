create function nimena_v2.can_finance_case(p_case uuid,p_version integer) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((auth.jwt()->>'aal')='aal2',false) and exists(
 select 1 from nimena_v2.cases c join nimena_v2.assignments s on s.case_id=c.id and s.office='finance' and s.user_id=auth.uid() and s.revoked_at is null
 join nimena_v2.appointments a on a.user_id=s.user_id and a.office=s.office and a.revoked_at is null and a.starts_at<=now() and (a.ends_at is null or a.ends_at>now())
 join nimena_v2.test_access t on t.user_id=s.user_id and t.enabled join auth.users u on u.id=s.user_id and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())
 where c.id=p_case and c.version=p_version and c.test_only and c.stage in ('conditions','active') and c.discarded_at is null and c.grade in ('student','graduate','associate') and c.initiator_id<>s.user_id and c.applicant_id is distinct from s.user_id
 and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=s.user_id)
 );
$$;
revoke all on function nimena_v2.can_finance_case(uuid,integer) from public,anon,authenticated;
create function nimena_v2.test_finance_detail(p_case uuid,p_version integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); result jsonb;
begin
 if not nimena_v2.can_finance_case(p_case,p_version) then raise exception 'Assigned Finance reviewer with MFA required';end if;
 select jsonb_build_object('id',c.id,'reference',c.reference,'grade',c.grade,'route',c.route,'stage',c.stage,'version',c.version,'name',v.snapshot->>'full_name','final_list_reference',(select fl.reference from nimena_v2.final_lists fl join nimena_v2.final_list_items i on i.list_id=fl.id where i.case_id=c.id and i.case_version=c.version and fl.approved_at is not null limit 1),'conditions',(select d.conditions from nimena_v2.council_decisions d where d.case_id=c.id and d.version=c.version order by d.recorded_at desc,d.id desc limit 1),
 'enabled_tariff',exists(select 1 from nimena_v2.tariffs t where t.grade=c.grade and t.enabled),'invoices',(select count(*) from nimena_v2.invoices i where i.case_id=c.id),'cleared',nimena_v2.has_clearance(c.id,c.version,'final_finance')) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version where c.id=p_case;
 return result;
end $$;
create function nimena_v2.confirm_test_finance(p_case uuid,p_version integer,p_no_real_payment boolean,p_note text,p_conflict_free boolean) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'conditions' or c.version<>p_version or not nimena_v2.can_finance_case(p_case,p_version) or p_conflict_free is distinct from true or p_no_real_payment is distinct from true or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Assigned Finance controlled test and confirmation required';end if;
 if not nimena_v2.has_clearance(c.id,c.version,'final_list') or not exists(select 1 from nimena_v2.final_lists fl join nimena_v2.final_list_items i on i.list_id=fl.id where i.case_id=c.id and i.case_version=c.version and fl.approved_at is not null and fl.content_digest=encode(sha256(convert_to(fl.content::text,'UTF8')),'hex')) then raise exception 'Locked final list required';end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and enabled) or exists(select 1 from nimena_v2.invoices where case_id=c.id) then raise exception 'Real tariff or invoice requires actual finance processing';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'final_finance',actor,'Controlled test only; not payment or tariff exemption',jsonb_build_object('controlled_test',true,'no_enabled_tariff',true,'note',btrim(p_note))) on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'finance','confirm_test_finance','conditions','conditions',btrim(p_note),jsonb_build_object('controlled_test',true,'no_real_payment',true));
end $$;
create function nimena_v2.activate_test_member(p_case uuid,p_version integer,p_date date,p_conditions_checked boolean,p_note text,p_conflict_free boolean) returns text language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; cond text;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'conditions' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate') or not nimena_v2.can_review_case(p_case,p_version,'secretariat') or p_conflict_free is distinct from true or p_conditions_checked is distinct from true or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Assigned Secretariat controlled activation required';end if;
 if p_date is null or p_date>current_date then raise exception 'Effective date not reached';end if;
 if not nimena_v2.has_clearance(c.id,c.version,'final_list') or not nimena_v2.has_clearance(c.id,c.version,'final_finance') or not exists(select 1 from nimena_v2.clearances f where f.case_id=c.id and f.version=c.version and f.kind='final_finance' and f.verified_by<>actor and f.revoked_at is null and f.details @> '{"controlled_test":true,"no_enabled_tariff":true}'::jsonb) then raise exception 'Separate controlled Finance clearance required';end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and enabled) or exists(select 1 from nimena_v2.invoices where case_id=c.id) then raise exception 'Real tariff or invoice requires actual finance processing';end if;
 select conditions into cond from nimena_v2.council_decisions where case_id=c.id and version=c.version and outcome in ('approved','approved_with_conditions') order by recorded_at desc,id desc limit 1;
 if not found then raise exception 'Council decision required';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'conditions',actor,'Controlled test conditions only; no institutional authority',jsonb_build_object('controlled_test',true,'effective_date',p_date::text,'recorded_conditions',coalesce(cond,''),'note',btrim(p_note))) on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.activate(c.id,c.version,p_note,true);
end $$;
CREATE OR REPLACE FUNCTION nimena_v2.dashboard()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=nimena_v2.verified_actor(); offices jsonb; own_cases jsonb; assigned jsonb;
begin
 select coalesce(jsonb_agg(office order by office),'[]'::jsonb) into offices from nimena_v2.appointments where user_id=u and revoked_at is null and starts_at<=now() and (ends_at is null or ends_at>now());
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) into own_cases from
 (select c.id,c.reference,c.grade,c.route,c.stage,c.version,c.created_at,v.snapshot,(select e.note from nimena_v2.events e where e.case_id=c.id and e.action='request_information' order by e.id desc limit 1) as information_request,exists(select 1 from nimena_v2.versions previous where previous.case_id=c.id and previous.submitted_at is not null) as previously_submitted from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version where c.initiator_id=u and c.discarded_at is null order by c.created_at desc limit 100) x;
 assigned:='[]'::jsonb;
 if (auth.jwt()->>'aal')='aal2' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.reference),'[]'::jsonb) into assigned from
 (select c.id,c.reference,c.grade,c.route,c.stage,c.version,a.office,case when (nimena_v2.can_review_case(c.id,c.version,a.office) or (a.office='finance' and nimena_v2.can_finance_case(c.id,c.version))) then v.snapshot->>'full_name' else null end as applicant_name,case when (nimena_v2.can_review_case(c.id,c.version,a.office) or (a.office='finance' and nimena_v2.can_finance_case(c.id,c.version))) then v.submitted_at else null end as submitted_at from nimena_v2.assignments a join nimena_v2.cases c on c.id=a.case_id join nimena_v2.versions v on v.case_id=c.id and v.version=c.version join nimena_v2.appointments ap on ap.user_id=a.user_id and ap.office=a.office where a.user_id=u and a.revoked_at is null and c.discarded_at is null and c.initiator_id<>u and c.applicant_id is distinct from u and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=u) and ap.revoked_at is null and ap.starts_at<=now() and (ap.ends_at is null or ap.ends_at>now()) and (a.office not in ('committee','committee_chair','board','board_chair') or (a.office in ('committee','committee_chair') and c.grade in ('student','graduate','associate','corporate')) or (a.office in ('board','board_chair') and c.grade in ('fellow','honorary'))) order by c.reference limit 200) x;
 end if;
 return jsonb_build_object('offices',offices,'own_cases',own_cases,'assigned',assigned,'membership',(select jsonb_build_object('number',r.membership_number,'grade',r.grade,'case_id',r.case_id,'effective_date',r.effective_date,'activated_at',r.activated_at) from nimena_v2.register r where r.user_id=u));
end $function$
;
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
 'collective_record',(select jsonb_build_object('meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'meeting_date',r.meeting_date,'evidence_reference',r.evidence_reference,'governance_reference',r.governance_reference,'participants',r.participants,'votes_for',r.votes_for,'votes_against',r.votes_against,'abstentions',r.abstentions,'recusals',r.recusals,'outcome',r.outcome,'conditions',r.conditions,'note',r.note,'recorded_at',r.recorded_at) from nimena_v2.collective_test_records r where r.case_id=c.id and r.version=c.version order by r.recorded_at desc,r.id desc limit 1),'council_record',(select jsonb_build_object('meeting_reference',r.meeting_reference,'resolution_reference',r.resolution_reference,'meeting_date',r.meeting_date,'outcome',r.outcome,'conditions',r.conditions,'recorded_at',r.recorded_at) from nimena_v2.council_decisions r where r.case_id=c.id and r.version=c.version order by r.recorded_at desc,r.id desc limit 1),'final_list',(select jsonb_build_object('id',l.id,'reference',l.reference,'version',l.version,'approved_at',l.approved_at,'content_digest',l.content_digest,'items',(select jsonb_agg(jsonb_build_object('reference',cc.reference,'name',i.applicant_name,'grade',i.approved_grade,'route',i.approved_route,'resolution_reference',cd.resolution_reference,'conditions',cd.conditions) order by cc.reference) from nimena_v2.final_list_items i join nimena_v2.cases cc on cc.id=i.case_id join nimena_v2.council_decisions cd on cd.id=i.decision_id where i.list_id=l.id)) from nimena_v2.final_lists l join nimena_v2.final_list_items ii on ii.list_id=l.id where ii.case_id=c.id and ii.case_version=c.version and p_office in ('council','council_chair') and not exists(select 1 from nimena_v2.final_list_items i where i.list_id=l.id and not nimena_v2.can_review_case(i.case_id,i.case_version,p_office)) order by l.version desc limit 1),'test_finance_ready',exists(select 1 from nimena_v2.clearances f where f.case_id=c.id and f.version=c.version and f.kind='final_finance' and f.revoked_at is null and (f.valid_until is null or f.valid_until>now()) and f.details @> '{"controlled_test":true,"no_enabled_tariff":true}'::jsonb),'test_screening_ready',nimena_v2.test_evidence_complete(c.id,c.version),'history',coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'office',x.office,'action',x.action,'stage',x.to_stage,'note',x.note,'created_at',x.created_at) order by x.id) from nimena_v2.events x where x.case_id=c.id),'[]'::jsonb)) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version left join auth.users u on u.id=c.applicant_id where c.id=p_case;
 return result;
end $function$
;
create function public.v2_test_finance_detail(p_case uuid,p_version integer) returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.test_finance_detail(p_case,p_version) $$;
create function public.v2_confirm_test_finance(p_case uuid,p_version integer,p_no_real_payment boolean,p_note text,p_conflict_free boolean) returns void language sql security invoker set search_path='' as $$ select nimena_v2.confirm_test_finance(p_case,p_version,p_no_real_payment,p_note,p_conflict_free) $$;
create function public.v2_activate_test_member(p_case uuid,p_version integer,p_date date,p_conditions_checked boolean,p_note text,p_conflict_free boolean) returns text language sql security invoker set search_path='' as $$ select nimena_v2.activate_test_member(p_case,p_version,p_date,p_conditions_checked,p_note,p_conflict_free) $$;
revoke all on function nimena_v2.test_finance_detail(uuid,integer),nimena_v2.confirm_test_finance(uuid,integer,boolean,text,boolean),nimena_v2.activate_test_member(uuid,integer,date,boolean,text,boolean),public.v2_test_finance_detail(uuid,integer),public.v2_confirm_test_finance(uuid,integer,boolean,text,boolean),public.v2_activate_test_member(uuid,integer,date,boolean,text,boolean) from public,anon,authenticated;
grant execute on function nimena_v2.test_finance_detail(uuid,integer),nimena_v2.confirm_test_finance(uuid,integer,boolean,text,boolean),nimena_v2.activate_test_member(uuid,integer,date,boolean,text,boolean),public.v2_test_finance_detail(uuid,integer),public.v2_confirm_test_finance(uuid,integer,boolean,text,boolean),public.v2_activate_test_member(uuid,integer,date,boolean,text,boolean) to authenticated;
notify pgrst,'reload schema';