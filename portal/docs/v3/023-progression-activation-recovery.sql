-- Staged 023: versioned controlled membership progression, Fellowship recognition and payment recovery.
-- Does not alter the V2 register or create real memberships.
begin;
alter table nimena_v3_config.test_register drop constraint test_register_grade_check, add constraint test_register_grade_check check(grade in ('student','graduate','associate','corporate','fellow'));
alter table nimena_v3_config.test_register drop constraint test_register_membership_number_check, add constraint test_register_membership_number_check check(length(btrim(membership_number)) between 1 and 200);
alter table nimena_v3_config.test_certificate_drafts drop constraint test_certificate_drafts_state_check, add constraint test_certificate_drafts_state_check check(state in ('awaiting_render','returned','superseded'));
alter table nimena_v3_config.test_certificate_events drop constraint test_certificate_events_action_check, add constraint test_certificate_events_action_check check(action in ('prepared','returned','superseded'));
create table nimena_v3_config.test_register_history(
 case_id uuid primary key references nimena_v3_config.intake_cases(id),user_id uuid not null references auth.users(id),
 register_id uuid not null references nimena_v3_config.test_register(id),record jsonb not null,
 successor_case uuid not null unique references nimena_v3_config.intake_cases(id),archived_by uuid not null references auth.users(id),archived_at timestamptz not null default now());
create table nimena_v3_config.test_recognition_records(
 id uuid primary key default gen_random_uuid(),case_id uuid not null,case_revision int not null,
 list_id uuid not null references nimena_v3_config.final_lists(id),finance_id uuid not null references nimena_v3_config.test_finance_reconciliations(id),
 actor_id uuid not null references auth.users(id),recognition_date date not null,evidence_reference text not null,authority_reference text not null,recorded_at timestamptz not null default now(),
 unique(case_id,case_revision),foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
alter table nimena_v3_config.test_register_history enable row level security;
alter table nimena_v3_config.test_recognition_records enable row level security;
revoke all on nimena_v3_config.test_register_history,nimena_v3_config.test_recognition_records from public,anon,authenticated,service_role;
create function nimena_v3_config.test_source_register_valid(p_case uuid,p_user uuid,p_grade text,p_number text) returns boolean language plpgsql stable set search_path='' as $$
begin
 if exists(select 1 from nimena_v3_config.test_register r where r.case_id=p_case and r.user_id=p_user and r.grade=p_grade and r.membership_number=p_number and nimena_v3_config.test_register_current(r.case_id)) then return true;end if;
 return exists(select 1 from nimena_v3_config.test_register_history h join nimena_v3_config.intake_cases c on c.id=h.case_id and c.revision=(h.record->>'case_revision')::int
 join nimena_v3_config.test_finance_reconciliations f on f.id=(h.record->>'finance_id')::uuid
 where h.case_id=p_case and h.user_id=p_user and h.record->>'grade'=p_grade and h.record->>'membership_number'=p_number
 and nimena_v3_config.institutional_stage(c.id,c.revision)='active_test' and nimena_v3_config.test_finance_current(c.id) and f.payments=nimena_v3_config.test_payment_packet(c.id));
end$$;
revoke all on function nimena_v3_config.test_source_register_valid(uuid,uuid,text,text) from public,anon,authenticated,service_role;
create or replace function nimena_v3_config.classification_current(p_case uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.intake_cases c join nimena_v3_config.test_grade_classifications x on x.case_id=c.id and x.case_revision=c.revision
 where c.id=p_case and c.grade in ('corporate','fellow')
 and (case x.source_kind when 'new' then c.grade='corporate' and not exists(select 1 from nimena_v2.register v where v.user_id=c.owner_id) and (not exists(select 1 from nimena_v3_config.test_register v where v.user_id=c.owner_id and v.case_id<>c.id) or exists(select 1 from nimena_v3_config.test_register_history h where h.case_id=c.id and h.user_id=c.owner_id)) and not exists(select 1 from public.user_roles v where v.user_id=c.owner_id and v.role='member' and v.revoked_at is null)
 when 'v2_register' then exists(select 1 from nimena_v2.register v join nimena_v2.test_access t on t.user_id=v.user_id and t.enabled
 where v.user_id=c.owner_id and v.case_id=x.source_case and v.grade=x.source_grade and v.membership_number=x.source_number)
 when 'v3_register' then nimena_v3_config.test_source_register_valid(x.source_case,c.owner_id,x.source_grade,x.source_number)
 else false end)
 and ((c.grade='corporate' and x.initial_code='A002' and x.subscription_code='B002' and x.admission_code=case when x.source_kind='new' then 'A007' when x.source_grade='graduate' then 'A011' when x.source_grade='associate' then 'A012' end)
 or (c.grade='fellow' and x.source_kind<>'new' and x.source_grade='corporate' and x.initial_code='A013' and x.admission_code='A006' and x.subscription_code='B001')));
$$;

create or replace function nimena_v3_config.test_fee_options(p_case uuid)
returns table(charge_code text,purpose text,amount_minor bigint,currency text,payable boolean)
language sql stable set search_path='' as $$
select t.charge_code,t.purpose,t.amount_minor,t.currency,
 case when t.charge_code=k.codes[1] then nimena_v3_config.institutional_stage(c.id,c.revision) in ('screening','review','conditions','active_test')
 else nimena_v3_config.institutional_stage(c.id,c.revision) in ('conditions','active_test') and nimena_v3_config.test_final_list_clear(c.id) end
 from nimena_v3_config.intake_cases c cross join lateral (select nimena_v3_config.classified_test_codes(c.id) as codes) k
 join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code=any(k.codes)
 where c.id=p_case and c.grade in ('student','graduate','associate','corporate','fellow') and c.state='test_ready'
 and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing'))
 and t.currency='NGN' and t.amount_kind='fixed' and t.amount_minor>0
 and (t.charge_code=k.codes[1] or nimena_v3_config.institutional_stage(c.id,c.revision) in ('conditions','active_test'));
$$;

create or replace function nimena_v3_config.post_approval_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();c nimena_v3_config.intake_cases%rowtype; l nimena_v3_config.final_lists%rowtype; f nimena_v3_config.test_finance_reconciliations%rowtype;r nimena_v3_config.test_register%rowtype;
 d jsonb;packet jsonb;stage text;office_name text;action_name text;rec jsonb;last_record nimena_v3_config.institutional_events%rowtype; eid uuid; eff date;member_name text; x nimena_v3_config.test_grade_classifications%rowtype; source_row nimena_v3_config.test_register%rowtype; recognition nimena_v3_config.test_recognition_records%rowtype; retained_number text;
begin
 if op not in ('detail','institutional_detail','institutional_action') then return nimena_v3_config.payment_test_dispatch(op,p);end if;
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if not found then raise exception 'Case unavailable';end if;
 stage:=nimena_v3_config.institutional_stage(c.id,c.revision);office_name:=p->>'office';action_name:=p->>'action';
 if op='institutional_action' and action_name not in ('reconcile_test_fees','activate_test_member','record_test_investiture','restore_test_member') then return nimena_v3_config.payment_test_dispatch(op,p);end if;
 if op in ('detail','institutional_detail') then d:=nimena_v3_config.payment_test_dispatch(op,p);end if;
 if c.grade not in ('student','graduate','associate','corporate','fellow') or stage not in ('conditions','active_test') then
 if op='institutional_action' then raise exception 'Post-approval action unavailable';end if;return d;end if;
 if op='detail' and c.owner_id is distinct from u then return d;end if;
 select * into l from nimena_v3_config.final_lists where case_id=c.id and case_revision=c.revision;
 select * into f from nimena_v3_config.test_finance_reconciliations where case_id=c.id and case_revision=c.revision order by recorded_at desc,id desc limit 1;
 select * into r from nimena_v3_config.test_register where case_id=c.id and case_revision=c.revision;
 packet:=nimena_v3_config.test_payment_packet(c.id);
 select * into x from nimena_v3_config.test_grade_classifications where case_id=c.id and case_revision=c.revision;
 select * into recognition from nimena_v3_config.test_recognition_records where case_id=c.id and case_revision=c.revision;
 if op in ('detail','institutional_detail') then
 return d||jsonb_build_object('post_approval',jsonb_build_object('payments',packet,'final_list_clear',nimena_v3_config.test_final_list_clear(c.id),
 'finance_clear',nimena_v3_config.test_finance_current(c.id),'finance_reference',f.id,
 'conditions',l.content->'cases'->0->>'conditions','progression',coalesce(x.source_kind<>'new',false),'retained_number',x.source_number,'recognition_required',c.grade='fellow','recognition_complete',recognition.id is not null,
 'member',case when r.id is not null then jsonb_build_object('id',r.id,'name',r.name,'membership_number',r.membership_number,'grade',r.grade,'effective_date',r.effective_date,'status',case when nimena_v3_config.test_register_current(c.id) then 'active_test' else 'on_hold' end) else null end));
 end if;
 if auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v3_config.institutional_can(c.id,u,office_name) or stage not in ('conditions','active_test')
 or (p->>'revision')::int is distinct from c.revision or p->>'list_id' is distinct from l.id::text or p->>'conflict_free' is distinct from 'yes'
 or not nimena_v3_config.test_final_list_clear(c.id) then raise exception 'Current approved packet and independent assigned office required';end if;
 select * into last_record from nimena_v3_config.institutional_events where case_id=c.id and case_revision=c.revision order by seq desc limit 1;
 if p->>'last_event' is distinct from last_record.id::text then raise exception 'Stale decision packet';end if;
 rec:=p->'record';
 if jsonb_typeof(rec) is distinct from 'object' or octet_length(rec::text)>20000 or length(btrim(coalesce(rec->>'reason',''))) not between 3 and 2000 or length(btrim(coalesce(rec->>'authority_reference',''))) not between 3 and 2000 then raise exception 'Reason and authority required';end if;
 if stage='active_test' and (r.id is null or action_name not in ('reconcile_test_fees','restore_test_member')) then raise exception 'Only current register recovery is permitted';end if;
 if action_name='reconcile_test_fees' then
 if office_name<>'finance' or not rec @> '{"sandbox_only":true,"payments_checked":true}'::jsonb or jsonb_array_length(packet)<>3 or exists(select 1 from jsonb_array_elements(packet) z where z->>'verified' is distinct from 'true') then raise exception 'All three provider-verified sandbox fees required';end if;
 if nimena_v3_config.test_finance_current(c.id) then return jsonb_build_object('id',f.id);end if;
 insert into nimena_v3_config.test_finance_reconciliations(case_id,case_revision,list_id,actor_id,payments,authority_reference,reason)
 values(c.id,c.revision,l.id,u,packet,rec->>'authority_reference',rec->>'reason') returning id into eid;
 elsif action_name='record_test_investiture' then
 if c.grade<>'fellow' or stage<>'conditions' or office_name<>'secretariat' or not nimena_v3_config.test_finance_current(c.id) or f.actor_id is not distinct from u
 or not rec @> '{"sandbox_only":true,"recognition_checked":true}'::jsonb or p->>'finance_id' is distinct from f.id::text
 or length(btrim(coalesce(rec->>'recognition_evidence',''))) not between 3 and 2000 or coalesce(rec->>'recognition_date','')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Verified post-payment recognition record required';end if;
 eff:=(rec->>'recognition_date')::date;
 if eff>current_date or eff<f.recorded_at::date then raise exception 'Recognition must follow verified payment reconciliation';end if;
 if recognition.id is not null then raise exception 'Recognition already recorded';end if;
 insert into nimena_v3_config.test_recognition_records(case_id,case_revision,list_id,finance_id,actor_id,recognition_date,evidence_reference,authority_reference)
 values(c.id,c.revision,l.id,f.id,u,eff,rec->>'recognition_evidence',rec->>'authority_reference') returning id into eid;
 elsif action_name='restore_test_member' then
 if stage<>'active_test' or office_name<>'secretariat' or f.actor_id is not distinct from u or not nimena_v3_config.test_finance_current(c.id)
 or p->>'finance_id' is distinct from f.id::text or not rec @> '{"sandbox_only":true,"conditions_checked":true,"recovery_checked":true}'::jsonb
 or length(btrim(coalesce(rec->>'conditions_evidence',''))) not between 3 and 2000 or nimena_v3_config.test_register_current(c.id) then raise exception 'Current recovery packet and independent verification required';end if;
 if c.grade='fellow' and recognition.id is null then raise exception 'Recognition record missing';end if;
 update nimena_v3_config.test_register set finance_id=f.id where id=r.id;
 insert into nimena_v3_config.institutional_events(case_id,case_revision,seq,actor_id,office,action,from_stage,to_stage,record)
 values(c.id,c.revision,last_record.seq+1,u,office_name,action_name,stage,'active_test',rec||jsonb_build_object('register_id',r.id,'previous_finance_id',r.finance_id,'finance_id',f.id,'test_only',true)) returning id into eid;
 elsif action_name='activate_test_member' then
 if office_name<>'secretariat' or f.actor_id is not distinct from u or not nimena_v3_config.test_finance_current(c.id)
 or stage<>'conditions' or not rec @> '{"sandbox_only":true,"conditions_checked":true}'::jsonb
 or p->>'finance_id' is distinct from f.id::text then raise exception 'Separate Finance reconciliation and new-member conditions required';end if;
 -- Serialize activations for one identity across cases.
 perform 1 from auth.users where id=c.owner_id for update;
 if c.grade in ('corporate','fellow') and not nimena_v3_config.classification_current(c.id) then raise exception 'Current grade classification required';end if;
 if c.grade='fellow' and (recognition.id is null or recognition.finance_id<>f.id) then raise exception 'Current formal investiture record required';end if;
 if coalesce(x.source_kind,'new')='new' then
  if not rec @> '{"new_member_checked":true}'::jsonb or exists(select 1 from nimena_v2.register m where m.user_id=c.owner_id) or exists(select 1 from public.user_roles ur where ur.user_id=c.owner_id and ur.role='member' and ur.revoked_at is null) or exists(select 1 from nimena_v3_config.test_register z where z.user_id=c.owner_id) then raise exception 'Existing membership requires approved progression workflow';end if;
  retained_number:='TEST-V3-'||upper(substr(replace(c.id::text,'-',''),1,16));
 else
  if not rec @> '{"source_checked":true}'::jsonb or nullif(btrim(x.source_number),'') is null then raise exception 'Verified source membership number required';end if;
  retained_number:=x.source_number;
  select * into source_row from nimena_v3_config.test_register where user_id=c.owner_id for update;
  if x.source_kind='v3_register' and (source_row.case_id is distinct from x.source_case or source_row.membership_number is distinct from retained_number or source_row.grade is distinct from x.source_grade or not nimena_v3_config.test_register_current(source_row.case_id)) then raise exception 'Source grade no longer current';end if;
  if x.source_kind='v2_register' and source_row.id is not null then raise exception 'Existing V3 register version must be used';end if;
 end if;
 if coalesce(rec->>'effective_date','')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Effective date required';end if;
 eff:=(rec->>'effective_date')::date;if eff>current_date or eff<l.locked_at::date or eff<last_record.created_at::date then raise exception 'Invalid effective date';end if;
 if length(btrim(coalesce(rec->>'conditions_evidence',''))) not between 3 and 2000 then raise exception 'Conditions completion evidence required';end if;
 member_name:=btrim(coalesce(c.payload->>'name',''));if length(member_name) not between 2 and 200 then raise exception 'Approved member name required';end if;
 if source_row.id is not null then
  insert into nimena_v3_config.test_register_history(case_id,user_id,register_id,record,successor_case,archived_by)
  values(source_row.case_id,c.owner_id,source_row.id,to_jsonb(source_row),c.id,u);
  with changed as (update nimena_v3_config.test_certificate_drafts set state='superseded' where register_id=source_row.id and case_id=source_row.case_id and state='awaiting_render' returning id)
  insert into nimena_v3_config.test_certificate_events(draft_id,actor_id,action,reason) select id,u,'superseded','Prior test grade superseded by an approved progression' from changed;
  update nimena_v3_config.test_register set case_id=c.id,case_revision=c.revision,name=member_name,grade=c.grade,effective_date=eff,list_id=l.id,finance_id=f.id,activated_by=u,activated_at=now(),
  conditions=jsonb_build_object('recorded_conditions',l.content->'cases'->0->>'conditions','completion_evidence',rec->>'conditions_evidence','authority_reference',rec->>'authority_reference','reason',rec->>'reason','prior_case',source_row.case_id,'prior_grade',source_row.grade,'verified_at',now()) where id=source_row.id returning id into eid;
 else
  insert into nimena_v3_config.test_register(case_id,case_revision,user_id,membership_number,name,grade,effective_date,list_id,finance_id,activated_by,conditions)
  values(c.id,c.revision,c.owner_id,retained_number,member_name,c.grade,eff,l.id,f.id,u,jsonb_build_object('recorded_conditions',l.content->'cases'->0->>'conditions','completion_evidence',rec->>'conditions_evidence','authority_reference',rec->>'authority_reference','reason',rec->>'reason','source_kind',coalesce(x.source_kind,'new'),'source_case',x.source_case,'source_grade',x.source_grade,'verified_at',now())) returning id into eid;
 end if;
 insert into nimena_v3_config.institutional_events(case_id,case_revision,seq,actor_id,office,action,from_stage,to_stage,record)
 values(c.id,c.revision,last_record.seq+1,u,office_name,action_name,stage,'active_test',rec||jsonb_build_object('register_id',eid,'finance_id',f.id,'list_id',l.id,'test_only',true));
 else raise exception 'Unknown post-approval action';end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,action_name,eid);
 return jsonb_build_object('id',eid);
end$$;

commit;
