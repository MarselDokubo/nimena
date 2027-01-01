-- Prevent concurrent nominee consent for two nominations and recheck nonmember status at activation.
create unique index honorary_one_accepted_account on nimena_v2.honorary_account_requests(target_id) where accepted_at is not null;
CREATE OR REPLACE FUNCTION nimena_v2.accept_honorary_account(p_case uuid, p_version integer, p_consent boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; r nimena_v2.honorary_account_requests%rowtype;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' or p_consent is distinct from true then raise exception 'Explicit nominee consent and MFA required';end if;
 -- Serialize acceptance across cases for this verified account.
 perform 1 from auth.users where id=actor for update;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.grade<>'honorary' or c.stage<>'conditions' or c.applicant_id is not null or not nimena_v2.honorary_link_eligible(c.id,actor) then raise exception 'Current eligible nomination required';end if;
 select * into r from nimena_v2.honorary_account_requests where case_id=c.id and version=c.version and target_id=actor and accepted_at is null and requested_at>now()-interval '7 days' for update;
 if not found or not nimena_v2.honorary_staff(r.requested_by,'secretariat') then raise exception 'Current independent invitation required';end if;
 perform nimena_v2.check_review_gates(c.id,c.version);
 if not nimena_v2.has_clearance(c.id,c.version,'final_list') then raise exception 'Final-list approval required';end if;
 update nimena_v2.cases set applicant_id=actor where id=c.id;
 update nimena_v2.honorary_account_requests set accepted_at=now() where case_id=c.id;
 insert into nimena_v2.operations_audit(actor_id,action,details) values(actor,'honorary_account_consent',jsonb_build_object('case_id',c.id,'version',c.version,'test_only',true));
 return true;
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.activate_test_member(p_case uuid, p_version integer, p_date date, p_conditions_checked boolean, p_note text, p_conflict_free boolean)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; cond text;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'conditions' or c.version<>p_version or not c.test_only or c.grade not in ('student','graduate','associate','corporate','fellow','honorary') or not nimena_v2.can_review_case(p_case,p_version,'secretariat') or p_conflict_free is distinct from true or p_conditions_checked is distinct from true or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Assigned Secretariat controlled activation required';end if;
 if c.grade in ('fellow','honorary') and not exists(select 1 from nimena_v2.recognition_records r join nimena_v2.clearances g on g.case_id=r.case_id and g.version=r.version and g.kind='recognition' and g.revoked_at is null and g.details->>'record_id'=r.id::text where r.case_id=c.id and r.version=c.version and r.status='invested' and r.event_date<=p_date) then raise exception 'Completed recognition and applicable effective date required';end if;
 if c.grade='honorary' then
 if not exists(select 1 from nimena_v2.honorary_account_requests r where r.case_id=c.id and r.version=c.version and r.target_id=c.applicant_id and r.accepted_at is not null) then raise exception 'Accepted nominee account link required';end if;
 perform 1 from auth.users where id=c.applicant_id for update;
 if not nimena_v2.honorary_link_eligible(c.id,c.applicant_id) then raise exception 'Nominee eligibility has changed; independent review required';end if;
 end if;
 if p_date is null or p_date>current_date then raise exception 'Effective date not reached';end if;
 if not nimena_v2.has_clearance(c.id,c.version,'final_list') or not nimena_v2.has_clearance(c.id,c.version,'final_finance') or not exists(select 1 from nimena_v2.clearances f where f.case_id=c.id and f.version=c.version and f.kind='final_finance' and f.verified_by<>actor and f.revoked_at is null and f.details @> '{"controlled_test":true,"no_enabled_tariff":true}'::jsonb) then raise exception 'Separate controlled Finance clearance required';end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and enabled) or exists(select 1 from nimena_v2.invoices where case_id=c.id) then raise exception 'Real tariff or invoice requires actual finance processing';end if;
 select conditions into cond from nimena_v2.council_decisions where case_id=c.id and version=c.version and outcome in ('approved','approved_with_conditions') order by recorded_at desc,id desc limit 1;
 if not found then raise exception 'Council decision required';end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details) values(c.id,c.version,'conditions',actor,'Controlled test conditions only; no institutional authority',jsonb_build_object('controlled_test',true,'effective_date',p_date::text,'recorded_conditions',coalesce(cond,''),'note',btrim(p_note))) on conflict(case_id,version,kind) do update set verified_by=excluded.verified_by,authority=excluded.authority,details=excluded.details,verified_at=now(),revoked_at=null,valid_until=null;
 return nimena_v2.activate(c.id,c.version,p_note,true);
end $function$
;
notify pgrst,'reload schema';
