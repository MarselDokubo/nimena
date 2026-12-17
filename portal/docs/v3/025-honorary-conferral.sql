-- Staged 025: Council-locked Honorary conferral amount and nominated test payer.
-- External payer arrangements are recorded but not charged by this owner-only sandbox adapter.
begin;
create table nimena_v3_config.test_honorary_register(
 id uuid primary key default gen_random_uuid(),case_id uuid not null unique,case_revision integer not null,
 nominee_name text not null,nominee_email text not null unique,identity_reference text not null,
 list_id uuid not null references nimena_v3_config.final_lists(id),finance_id uuid not null references nimena_v3_config.test_finance_reconciliations(id),
 recognition_id uuid not null references nimena_v3_config.test_recognition_records(id),
 effective_date date not null,registered_by uuid not null references auth.users(id),recorded_at timestamptz not null default now(),
 foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
alter table nimena_v3_config.test_honorary_register enable row level security;
revoke all on nimena_v3_config.test_honorary_register from public,anon,authenticated,service_role;
create or replace function nimena_v3_config.institutional_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); ar text; c nimena_v3_config.intake_cases%rowtype; cid uuid; stage text; body_name text; office_name text; action_name text; next_stage text; d jsonb; gates jsonb; rec jsonb; k text; last_record nimena_v3_config.institutional_events%rowtype; list_row nimena_v3_config.final_lists%rowtype; eid uuid;
begin
 select a.role into ar from nimena_v3_config.actors a join auth.users x on x.id=a.user_id and x.email_confirmed_at is not null and not coalesce(x.is_anonymous,false) and (x.banned_until is null or x.banned_until<now()) where a.user_id=u and a.enabled;
 if ar is null then raise exception 'Verified actor required';end if;
 if op='catalog' then
 if ar='officer' then return jsonb_build_object('role',ar);end if;
 d:=nimena_v3_config.professional_sponsor_dispatch(op,p);
 if ar='reviewer' then d:=jsonb_set(d,'{forms}',(select coalesce(jsonb_agg(to_jsonb(f)),'[]') from nimena_v3_config.form_profiles f where exists(select 1 from nimena_v3_config.reviewer_offices o where o.user_id=u and o.enabled and o.body=f.review_body)));end if;return d;
 end if;
 if op='institutional_queue' then
 if ar not in ('officer','reviewer') or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Officer MFA required';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('case_id',q.id,'grade',q.grade,'route',q.route_code,'revision',q.revision,'office',a.office,'stage',nimena_v3_config.institutional_stage(q.id,q.revision)) order by q.created_at desc)
 from nimena_v3_config.institutional_assignments a join nimena_v3_config.intake_cases q on q.id=a.case_id where a.user_id=u and q.state='test_ready' and nimena_v3_config.institutional_can(q.id,u,a.office)),'[]');
 end if;
 if op='create' and p->>'grade'='honorary' and p->>'route'='council' and (ar<>'nominator' or auth.jwt()->>'aal' is distinct from 'aal2' or not(nimena_v3_config.office_current(u,'secretariat') or nimena_v3_config.office_current(u,'council'))) then raise exception 'Authorised Council nomination entry required';end if;
 if op in ('create','respond','sponsor_queue') then return nimena_v3_config.professional_sponsor_dispatch(op,p);end if;
 if ar='officer' and op not in ('institutional_detail','institutional_action') then raise exception 'Officer operation unavailable';end if;
 cid:=(p->>'case_id')::uuid;select * into c from nimena_v3_config.intake_cases where id=cid for update;if not found then raise exception 'Case unavailable';end if;
 stage:=nimena_v3_config.institutional_stage(cid,c.revision);gates:=nimena_v3_config.institutional_gates(cid);
 select f.review_body into body_name from nimena_v3_config.form_profiles f where f.grade=c.grade and f.rule_version=c.rule_version;
 if op='detail' then
 d:=nimena_v3_config.professional_sponsor_dispatch(op,p);
 return d||jsonb_build_object('institutional',jsonb_build_object('stage',stage,'gates',gates),'nomination_clear',nimena_v3_config.nomination_clear(cid));end if;
 if op in ('professional_finding','cm3') then
 if stage<>'review' or not gates @> '{"initial_finance":true,"sponsorship_or_nomination":true,"revision_current":true}'::jsonb then raise exception 'Screening, payment and endorsement gates required';end if;
 if c.grade='honorary' then return nimena_v3_config.correction_dispatch(op,p);end if;end if;
 if op in ('evidence_review','portfolio_add','evidence_add','request_correction') and stage not in ('screening','review') then raise exception 'Locked assessment; authorised return required';end if;
 if op not in ('institutional_detail','institutional_action') then return nimena_v3_config.professional_sponsor_dispatch(op,p);end if;
 office_name:=p->>'office';
 if ar not in ('officer','reviewer') or auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v3_config.institutional_can(cid,u,office_name) then raise exception 'Assigned independent office required';end if;
 select * into last_record from nimena_v3_config.institutional_events where case_id=cid and case_revision=c.revision order by seq desc limit 1;
 select * into list_row from nimena_v3_config.final_lists where case_id=cid and case_revision=c.revision;
 if op='institutional_detail' then
 return jsonb_build_object('case_id',cid,'revision',c.revision,'grade',c.grade,'route',c.route_code,'stage',stage,'office',office_name,'body',body_name,'gates',gates,
 'last_event',last_record.id,'final_list',case when list_row.id is not null then to_jsonb(list_row)-'locked_by' else null end,
 'events',(select coalesce(jsonb_agg(to_jsonb(e)-'actor_id' order by e.seq),'[]') from nimena_v3_config.institutional_events e where e.case_id=cid and e.case_revision=c.revision),
 'nomination',(select to_jsonb(v)-'actor_id' from nimena_v3_config.nomination_verifications v where v.case_id=cid and v.case_revision=c.revision),
 'name',case when c.grade='honorary' then c.payload->>'nominee' else c.payload->>'name' end,
 'motion',case when c.grade='honorary' and c.route_code='council' then c.payload->>'motion' else null end,'resolution',case when c.grade='honorary' and c.route_code='council' then c.payload->>'resolution' else null end);
 end if;
 if (p->>'revision')::int is distinct from c.revision or p->>'last_event' is distinct from coalesce(last_record.id::text,'') or not gates @> '{"revision_current":true}'::jsonb or p->>'conflict_free' is distinct from 'yes' then raise exception 'Stale packet or conflict';end if;
 action_name:=p->>'action';rec:=p->'record';
 if jsonb_typeof(rec) is distinct from 'object' or octet_length(rec::text)>30000 then raise exception 'Invalid record';end if;
 foreach k in array array['reason','authority_reference'] loop if length(btrim(coalesce(rec->>k,''))) not between 3 and 2000 then raise exception 'Reason and authority required';end if;end loop;
 if action_name='verify_nomination' then
 if c.grade<>'honorary' or c.route_code<>'council' or stage<>'screening' or office_name<>'secretariat' or not rec @> '{"nonmember_checked":true,"package_checked":true,"collective_motion_checked":true,"conflict_free":true}'::jsonb then raise exception 'Independent Council nomination verification required';end if;
 foreach k in array array['register_reference','identity_reference','contribution_reference','motion_reference'] loop if length(btrim(coalesce(rec->>k,''))) not between 3 and 2000 then raise exception 'Independent verification reference required';end if;end loop;
 insert into nimena_v3_config.nomination_verifications(case_id,case_revision,actor_id,record) values(cid,c.revision,u,rec) returning id into eid;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,action_name,eid);return jsonb_build_object('id',eid);
 end if;
 if office_name is distinct from (case stage when 'screening' then 'secretariat' when 'review' then body_name when 'chair' then body_name||'_chair' when 'national' then 'national_chair' when 'council' then 'council' when 'final_list' then 'council_chair' else null end) then raise exception 'Wrong office or stage';end if;
 if exists(select 1 from nimena_v3_config.institutional_events e where e.case_id=cid and e.case_revision=c.revision and e.actor_id=u and e.office<>office_name and e.action not in ('return','defer')) then raise exception 'Separate independent officer required';end if;
 if action_name='return' and stage in ('chair','national','council') then next_stage:='review';
 elsif action_name='defer' and stage in ('screening','review','chair','national','council') then next_stage:='deferred';
 elsif stage='screening' and action_name='screen' then
 if not gates @> '{"policy":true,"initial_finance":true,"sponsorship_or_nomination":true,"evidence":true}'::jsonb then raise exception 'Screening prerequisites incomplete';end if;next_stage:='review';
 elsif stage='review' and action_name='recommend' then next_stage:='chair';
 elsif stage='chair' and action_name='approve' then next_stage:='national';
 elsif stage='national' and action_name='approve' then next_stage:='council';
 elsif stage='council' and action_name in ('approve','decline') then next_stage:=case action_name when 'approve' then 'final_list' else 'declined' end;
 elsif stage='final_list' and action_name='approve_list' then
 if list_row.id is null or p->>'list_id' is distinct from list_row.id::text or last_record.id is distinct from list_row.council_event then raise exception 'Exact locked list required';end if;
 rec:=rec||jsonb_build_object('list_id',list_row.id,'exact_contents',list_row.content);next_stage:='conditions';
 else raise exception 'Action unavailable';end if;
 if action_name='recommend' or (stage='council' and action_name in ('approve','decline')) then
 if not rec @> '{"collective_record":true,"quorum_confirmed":true}'::jsonb or length(btrim(coalesce(rec->>'meeting_reference',''))) not between 3 and 2000 or length(btrim(coalesce(rec->>'quorum_reference',''))) not between 3 and 2000 then raise exception 'Collective governance record required';end if;end if;
 if next_stage in ('chair','national','council','final_list','conditions') and not gates @> '{"policy":true,"initial_finance":true,"sponsorship_or_nomination":true,"evidence":true,"professional":true,"cm3_independent":true}'::jsonb then raise exception 'Prior gate incomplete';end if;
 insert into nimena_v3_config.institutional_events(case_id,case_revision,seq,actor_id,office,action,from_stage,to_stage,record)
 values(cid,c.revision,coalesce(last_record.seq,0)+1,u,office_name,action_name,stage,next_stage,rec||jsonb_build_object('prior_event',last_record.id,'grade',c.grade,'route',c.route_code,'rule_version',c.rule_version,'conflict_free',true,'test_only',true,'gates',gates)) returning id into eid;
 if next_stage='final_list' and c.grade='honorary' then
 if jsonb_typeof(rec->'conferral_amount_minor') is distinct from 'number' or (rec->>'conferral_amount_minor')!~'^[0-9]{1,12}$'
 or not exists(select 1 from nimena_v3_config.monetary_catalogue t where t.rule_version=c.rule_version and t.charge_code='A015' and t.basis='honorary' and t.currency='NGN' and t.amount_kind='minimum' and (rec->>'conferral_amount_minor')::bigint>=t.amount_minor)
 or coalesce(rec->>'payer_basis','') not in ('nominee','nominator','sponsor','organisation','endowment')
 or coalesce(rec->>'payer_email','')!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or length(rec->>'payer_email')>254
 or length(btrim(coalesce(rec->>'funding_authority',''))) not between 3 and 2000 then raise exception 'Council-approved conferral amount, payer and funding arrangement required';end if;
 end if;
 if next_stage='final_list' then
 insert into nimena_v3_config.final_lists(case_id,case_revision,council_event,content,locked_by)
 values(cid,c.revision,eid,jsonb_build_object('version',1,'cases',jsonb_build_array(jsonb_build_object('case_id',cid,'revision',c.revision,'name',case when c.grade='honorary' then c.payload->>'nominee' else c.payload->>'name' end,'grade',c.grade,'route',c.route_code,'council_event',eid,'council_reference',rec->>'meeting_reference','conditions',rec->>'conditions')||case when c.grade='honorary' then jsonb_build_object('conferral',jsonb_build_object('charge_code','A015','amount_minor',(rec->>'conferral_amount_minor')::bigint,'currency','NGN','payer_basis',rec->>'payer_basis','payer_email',lower(btrim(rec->>'payer_email')),'funding_authority',rec->>'funding_authority')) else '{}'::jsonb end)),u);end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'institutional_'||action_name,eid);return jsonb_build_object('id',eid,'stage',next_stage);
end$$;

create function nimena_v3_config.honorary_fee_option(p_case uuid) returns table(charge_code text,purpose text,amount_minor bigint,currency text,payable boolean)
language sql stable set search_path='' as $$
select t.charge_code,t.purpose,(l.content->'cases'->0->'conferral'->>'amount_minor')::bigint,t.currency,
 nimena_v3_config.test_final_list_clear(c.id)
 from nimena_v3_config.intake_cases c join nimena_v3_config.final_lists l on l.case_id=c.id and l.case_revision=c.revision
 join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code='A015' and t.basis='honorary' and t.amount_kind='minimum'
 join auth.users u on u.id=c.owner_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 where c.id=p_case and c.grade='honorary' and c.state='test_ready' and nimena_v3_config.institutional_stage(c.id,c.revision) in ('conditions','active_test')
 and l.content->'cases'->0->'conferral'->>'charge_code'='A015' and l.content->'cases'->0->'conferral'->>'currency'='NGN'
 and l.content->'cases'->0->'conferral'->>'payer_basis'='nominator' and l.content->'cases'->0->'conferral'->>'payer_email'=lower(u.email)
 and (l.content->'cases'->0->'conferral'->>'amount_minor')::bigint>=t.amount_minor
 and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing'));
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
 and (t.charge_code=k.codes[1] or nimena_v3_config.institutional_stage(c.id,c.revision) in ('conditions','active_test'))
 union all select * from nimena_v3_config.honorary_fee_option(p_case);
$$;


create or replace function nimena_v3_config.payment_test_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c nimena_v3_config.intake_cases%rowtype; a nimena_v3_config.payment_test_attempts%rowtype; t record; d jsonb; em text; code text; items jsonb;
begin
 if op not in ('payment_test_reserve','payment_test_status','detail') then return nimena_v3_config.institutional_dispatch(op,p);end if;
 d:=nimena_v3_config.institutional_dispatch('detail',jsonb_build_object('case_id',p->>'case_id'));
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if c.owner_id is distinct from u or c.grade not in ('student','graduate','associate','corporate','fellow','honorary') or c.state<>'test_ready' or d->>'correction_active'='true' then
 if op='detail' then return d;end if;raise exception 'Current owned standard application required';end if;
 if op='detail' then
 select coalesce(jsonb_agg(jsonb_build_object('charge_code',f.charge_code,'purpose',f.purpose,'payable',f.payable,'amount_minor',f.amount_minor,'currency',f.currency,'state',coalesce(z.state,'not_started'),'reference',z.reference) order by f.charge_code),'[]') into items
 from nimena_v3_config.test_fee_options(c.id) f left join lateral
 (select x.state,x.reference from nimena_v3_config.payment_test_attempts x where x.case_id=c.id and x.case_revision=c.revision and x.charge_code=f.charge_code order by x.created_at desc,x.reference desc limit 1) z on true;
 return d||jsonb_build_object('payment_items',items,'payment_test',items->0);
 end if;
 code:=coalesce(nullif(p->>'charge_code',''),case c.grade when 'student' then 'A004' when 'graduate' then 'A003' when 'associate' then 'A005' when 'corporate' then 'A002' when 'fellow' then 'A013' when 'honorary' then 'A015' end);
 select * into t from nimena_v3_config.test_fee_options(c.id) f where f.charge_code=code;
 if not found then if op='detail' then return d;end if;raise exception 'Tariff unavailable';end if;
 select * into a from nimena_v3_config.payment_test_attempts where case_id=c.id and case_revision=c.revision and charge_code=t.charge_code order by created_at desc,reference desc limit 1;
 if (p->>'revision')::int is distinct from c.revision then raise exception 'Stale application';end if;
 if op='payment_test_status' then if a.reference is null or p->>'reference' is distinct from a.reference then raise exception 'Payment unavailable';end if;return to_jsonb(a);end if;
 if not exists(select 1 from nimena_v3_config.test_fee_options(c.id) f where f.charge_code=code and f.payable) then raise exception 'Charge not currently payable';end if;
 if a.state in ('initializing','ready','init_unknown','verified') then return to_jsonb(a)||jsonb_build_object('fresh',false);end if;
 select lower(email) into em from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false);
 if em is null then raise exception 'Verified payer required';end if;
 if c.grade='honorary' and (auth.jwt()->>'aal' is distinct from 'aal2' or not exists(select 1 from nimena_v3_config.actors x where x.user_id=u and x.role='nominator' and x.enabled)) then raise exception 'Authorised nominated test payer required';end if;
 insert into nimena_v3_config.payment_test_attempts(reference,case_id,case_revision,charge_code,payer_id,payer_email,amount_minor,currency)
 values('NIMV3TEST-'||replace(gen_random_uuid()::text,'-',''),c.id,c.revision,t.charge_code,u,em,t.amount_minor,t.currency) returning * into a;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'payment_test_reserved',c.id);
 return to_jsonb(a)||jsonb_build_object('fresh',true);
end$$;

create or replace function nimena_v3_config.lifecycle_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r jsonb;
begin
 if op not in ('notice_list','notice_read','sandbox_receipt') then return nimena_v3_config.admin_dispatch(op,p);end if;
 if not exists(select 1 from nimena_v3_config.actors a join auth.users x on x.id=a.user_id where a.user_id=u and a.enabled and x.email_confirmed_at is not null and not coalesce(x.is_anonymous,false) and (x.banned_until is null or x.banned_until<now()) and (a.role in ('applicant','nominator','benefactor') or auth.jwt()->>'aal'='aal2')) then raise exception 'Verified session required';end if;
 if op='notice_list' then
 return coalesce((select jsonb_agg(to_jsonb(n) order by n.created_at desc,n.id) from (select id,case_id,case_revision,kind,created_at,read_at,email_state from nimena_v3_config.lifecycle_notices where recipient_id=u order by created_at desc,id limit 100) n),'[]');
 elsif op='notice_read' then
 update nimena_v3_config.lifecycle_notices set read_at=coalesce(read_at,now()) where id=(p->>'id')::uuid and recipient_id=u;
 return jsonb_build_object('ok',found);
 end if;
 select jsonb_build_object('reference',a.reference,'receipt','TEST-REC-'||substr(a.reference,11),'amount_kobo',a.amount_minor,'currency',a.currency,'grade',c.grade,'description',t.purpose,'case_reference',c.id,'paid_at',a.paid_at,'applicant_name',coalesce(case when c.grade='honorary' then s.content->'payload'->>'nominee' else s.content->'payload'->>'name' end,'Not recorded'))
 into r from nimena_v3_config.payment_test_attempts a
 join nimena_v3_config.intake_cases c on c.id=a.case_id
 join nimena_v3_config.intake_snapshots s on s.case_id=a.case_id and s.revision=a.case_revision
 join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code=a.charge_code
 where a.reference=p->>'reference' and a.payer_id=u and c.owner_id=u and a.state='verified' and a.paid_at is not null and a.provider_id is not null and a.currency='NGN' and (a.amount_minor=t.amount_minor or (a.charge_code='A015' and a.amount_minor>=t.amount_minor and exists(select 1 from nimena_v3_config.final_lists l where l.case_id=a.case_id and l.case_revision=a.case_revision and (l.content->'cases'->0->'conferral'->>'amount_minor')::bigint=a.amount_minor)));
 return r;
end$$;


create or replace function nimena_v3_config.test_finance_current(p_case uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.intake_cases c
 join nimena_v3_config.final_lists l on l.case_id=c.id and l.case_revision=c.revision
 join nimena_v3_config.test_finance_reconciliations f on f.id=(select x.id from nimena_v3_config.test_finance_reconciliations x where x.case_id=c.id and x.case_revision=c.revision order by x.recorded_at desc,x.id desc limit 1)
 where c.id=p_case and f.list_id=l.id and f.payments=nimena_v3_config.test_payment_packet(c.id)
 and jsonb_array_length(f.payments)=case when c.grade='honorary' then 1 else 3 end and not exists(select 1 from jsonb_array_elements(f.payments) z where z->>'verified' is distinct from 'true')
 and nimena_v3_config.test_final_list_clear(c.id));
$$;

create function nimena_v3_config.honorary_conferral_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();c nimena_v3_config.intake_cases%rowtype;l nimena_v3_config.final_lists%rowtype;f nimena_v3_config.test_finance_reconciliations%rowtype;
 r nimena_v3_config.test_honorary_register%rowtype;i nimena_v3_config.test_recognition_records%rowtype;last_record nimena_v3_config.institutional_events%rowtype;
 d jsonb;rec jsonb;packet jsonb;arrangement jsonb;stage text;office_name text;action_name text;eid uuid;eff date;verification jsonb;
begin
 if op not in ('detail','institutional_detail','institutional_action') then return nimena_v3_config.honorary_dispatch(op,p);end if;
 if op='institutional_action' and p->>'action' not in ('reconcile_honorary_test','record_honorary_recognition','register_honorary_test','restore_honorary_test') then return nimena_v3_config.honorary_dispatch(op,p);end if;
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if not found then raise exception 'Case unavailable';end if;
 if c.grade<>'honorary' then return nimena_v3_config.honorary_dispatch(op,p);end if;
 if op in ('detail','institutional_detail') then d:=nimena_v3_config.honorary_dispatch(op,p);end if;
 stage:=nimena_v3_config.institutional_stage(c.id,c.revision);office_name:=p->>'office';action_name:=p->>'action';
 if stage not in ('conditions','active_test') then if op='institutional_action' then raise exception 'Final-list approval required';end if;return d;end if;
 if op='detail' and c.owner_id<>u then return d;end if;
 select * into l from nimena_v3_config.final_lists where case_id=c.id and case_revision=c.revision;
 select * into f from nimena_v3_config.test_finance_reconciliations where case_id=c.id and case_revision=c.revision order by recorded_at desc,id desc limit 1;
 select * into i from nimena_v3_config.test_recognition_records where case_id=c.id and case_revision=c.revision;
 select * into r from nimena_v3_config.test_honorary_register where case_id=c.id and case_revision=c.revision;
 packet:=nimena_v3_config.test_payment_packet(c.id);arrangement:=l.content->'cases'->0->'conferral';
 if op in ('detail','institutional_detail') then
 return d||jsonb_build_object('honorary_conferral',jsonb_build_object('arrangement',arrangement,'payments',packet,'finance_clear',nimena_v3_config.test_finance_current(c.id),'finance_id',f.id,
 'final_list_clear',nimena_v3_config.test_final_list_clear(c.id),'recognition_complete',i.id is not null,'registered',r.id is not null,
 'current',r.id is not null and r.finance_id=f.id and nimena_v3_config.test_finance_current(c.id),'effective_date',r.effective_date,'recognition_date',i.recognition_date));
 end if;
 if auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v3_config.institutional_can(c.id,u,office_name)
 or (p->>'revision')::int is distinct from c.revision or p->>'list_id' is distinct from l.id::text or p->>'conflict_free' is distinct from 'yes'
 or not nimena_v3_config.test_final_list_clear(c.id) then raise exception 'Independent current final-list packet required';end if;
 select * into last_record from nimena_v3_config.institutional_events where case_id=c.id and case_revision=c.revision order by seq desc limit 1;
 if p->>'last_event' is distinct from last_record.id::text then raise exception 'Stale institutional packet';end if;
 rec:=p->'record';
 if jsonb_typeof(rec) is distinct from 'object' or not rec @> '{"sandbox_only":true}'::jsonb or length(btrim(coalesce(rec->>'reason',''))) not between 3 and 2000 or length(btrim(coalesce(rec->>'authority_reference',''))) not between 3 and 2000 then raise exception 'Test authority and reasons required';end if;
 if action_name='reconcile_honorary_test' then
 if office_name<>'finance' or not rec @> '{"payments_checked":true}'::jsonb or jsonb_array_length(packet)<>1 or packet->0->>'verified' is distinct from 'true' then raise exception 'Exact provider-verified A015 transaction required';end if;
 if nimena_v3_config.test_finance_current(c.id) then return jsonb_build_object('id',f.id);end if;
 insert into nimena_v3_config.test_finance_reconciliations(case_id,case_revision,list_id,actor_id,payments,authority_reference,reason) values(c.id,c.revision,l.id,u,packet,rec->>'authority_reference',rec->>'reason') returning id into eid;
 else
 if office_name<>'secretariat' or f.actor_id is not distinct from u or p->>'finance_id' is distinct from f.id::text or not nimena_v3_config.test_finance_current(c.id) then raise exception 'Separate Finance verification required';end if;
 if action_name='record_honorary_recognition' then
 if stage<>'conditions' or i.id is not null or not rec @> '{"recognition_checked":true}'::jsonb or coalesce(rec->>'recognition_date','')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or length(btrim(coalesce(rec->>'recognition_evidence',''))) not between 3 and 2000 then raise exception 'Formal recognition record required';end if;
 eff:=(rec->>'recognition_date')::date;if eff>current_date or eff<f.recorded_at::date then raise exception 'Recognition must follow payment reconciliation';end if;
 insert into nimena_v3_config.test_recognition_records(case_id,case_revision,list_id,finance_id,actor_id,recognition_date,evidence_reference,authority_reference)
 values(c.id,c.revision,l.id,f.id,u,eff,rec->>'recognition_evidence',rec->>'authority_reference') returning id into eid;
 elsif action_name='register_honorary_test' then
 if stage<>'conditions' or r.id is not null or i.id is null or not rec @> '{"conditions_checked":true,"nonmember_checked":true}'::jsonb or coalesce(rec->>'effective_date','')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or length(btrim(coalesce(rec->>'conditions_evidence',''))) not between 3 and 2000 then raise exception 'Complete recognition and conditions required';end if;
 eff:=(rec->>'effective_date')::date;if eff>current_date or eff<i.recognition_date then raise exception 'Invalid effective date';end if;
 select v.record into verification from nimena_v3_config.nomination_verifications v where v.case_id=c.id and v.case_revision=c.revision;
 if not nimena_v3_config.honorary_nonmember_email(c.id) or length(btrim(coalesce(verification->>'identity_reference',''))) not between 3 and 2000 then raise exception 'Nominee verification required';end if;
 insert into nimena_v3_config.test_honorary_register(case_id,case_revision,nominee_name,nominee_email,identity_reference,list_id,finance_id,recognition_id,effective_date,registered_by)
 values(c.id,c.revision,c.payload->>'nominee',lower(btrim(c.payload->>'nominee_email')),verification->>'identity_reference',l.id,f.id,i.id,eff,u) returning id into eid;
 insert into nimena_v3_config.institutional_events(case_id,case_revision,seq,actor_id,office,action,from_stage,to_stage,record) values(c.id,c.revision,last_record.seq+1,u,office_name,action_name,stage,'active_test',rec||jsonb_build_object('honorary_register_id',eid,'test_only',true));
 elsif action_name='restore_honorary_test' then
 if stage<>'active_test' or r.id is null or i.id is null or r.finance_id=f.id or not rec @> '{"conditions_checked":true,"recovery_checked":true}'::jsonb or length(btrim(coalesce(rec->>'conditions_evidence',''))) not between 3 and 2000 then raise exception 'Current test recognition recovery required';end if;
 update nimena_v3_config.test_honorary_register set finance_id=f.id where id=r.id;
 insert into nimena_v3_config.institutional_events(case_id,case_revision,seq,actor_id,office,action,from_stage,to_stage,record) values(c.id,c.revision,last_record.seq+1,u,office_name,action_name,stage,'active_test',rec||jsonb_build_object('honorary_register_id',r.id,'previous_finance_id',r.finance_id,'finance_id',f.id,'test_only',true)) returning id into eid;
 else raise exception 'Unknown conferral action';end if;end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,action_name,eid);return jsonb_build_object('id',eid);
end$$;
revoke all on function nimena_v3_config.honorary_fee_option(uuid),nimena_v3_config.honorary_conferral_dispatch(text,jsonb) from public,anon,authenticated,service_role;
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
 return nimena_v3_config.honorary_conferral_dispatch(op,p);
end$function$;
commit;
