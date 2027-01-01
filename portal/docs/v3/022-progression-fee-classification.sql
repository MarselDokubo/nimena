-- Staged classification and non-cumulative fee options for Corporate/Fellow controlled tests.
-- A classification is a tariff determination, not verification of academic or professional eligibility.
begin;
create table nimena_v3_config.test_grade_classifications(
 case_id uuid not null,case_revision integer not null,source_kind text not null check(source_kind in ('new','v2_register','v3_register')),
 source_case uuid,source_grade text,source_number text,
 initial_code text not null,admission_code text not null,subscription_code text not null,
 classified_by uuid not null references auth.users(id),authority_reference text not null,reason text not null,recorded_at timestamptz not null default now(),
 primary key(case_id,case_revision),foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
alter table nimena_v3_config.test_grade_classifications enable row level security;
revoke all on nimena_v3_config.test_grade_classifications from public,anon,authenticated,service_role;
create function nimena_v3_config.classification_current(p_case uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.intake_cases c join nimena_v3_config.test_grade_classifications x on x.case_id=c.id and x.case_revision=c.revision
 where c.id=p_case and c.grade in ('corporate','fellow')
 and (case x.source_kind when 'new' then c.grade='corporate' and not exists(select 1 from nimena_v2.register v where v.user_id=c.owner_id) and not exists(select 1 from nimena_v3_config.test_register v where v.user_id=c.owner_id and v.case_id<>c.id) and not exists(select 1 from public.user_roles v where v.user_id=c.owner_id and v.role='member' and v.revoked_at is null)
 when 'v2_register' then exists(select 1 from nimena_v2.register v join nimena_v2.test_access t on t.user_id=v.user_id and t.enabled
 where v.user_id=c.owner_id and v.case_id=x.source_case and v.grade=x.source_grade and v.membership_number=x.source_number)
 when 'v3_register' then exists(select 1 from nimena_v3_config.test_register v where v.user_id=c.owner_id and v.case_id=x.source_case and v.grade=x.source_grade and v.membership_number=x.source_number and nimena_v3_config.test_register_current(v.case_id))
 else false end)
 and ((c.grade='corporate' and x.initial_code='A002' and x.subscription_code='B002' and x.admission_code=case when x.source_kind='new' then 'A007' when x.source_grade='graduate' then 'A011' when x.source_grade='associate' then 'A012' end)
 or (c.grade='fellow' and x.source_kind<>'new' and x.source_grade='corporate' and x.initial_code='A013' and x.admission_code='A006' and x.subscription_code='B001')));
$$;
create function nimena_v3_config.classified_test_codes(p_case uuid) returns text[] language sql stable set search_path='' as $$
select case c.grade when 'student' then array['A004','A009','B005'] when 'graduate' then array['A003','A008','B003'] when 'associate' then array['A005','A010','B004']
 else case when nimena_v3_config.classification_current(c.id) then array[x.initial_code,x.admission_code,x.subscription_code] else '{}'::text[] end end
 from nimena_v3_config.intake_cases c left join nimena_v3_config.test_grade_classifications x on x.case_id=c.id and x.case_revision=c.revision where c.id=p_case;
$$;
create or replace function nimena_v3_config.payment_test_clear(p_case uuid) returns boolean language sql stable set search_path='' as $$
select coalesce((select c.grade='honorary' or exists(select 1 from nimena_v3_config.payment_test_attempts a join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code=a.charge_code
 where a.case_id=c.id and a.case_revision=c.revision and a.payer_id=c.owner_id and a.state='verified'
 and a.provider_id is not null and a.paid_at is not null and a.amount_minor=t.amount_minor and a.currency=t.currency
 and a.charge_code=(nimena_v3_config.classified_test_codes(c.id))[1])
 from nimena_v3_config.intake_cases c where c.id=p_case and c.state='test_ready' and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing'))),false);
$$;
create or replace function nimena_v3_config.test_fee_options(p_case uuid)
returns table(charge_code text,purpose text,amount_minor bigint,currency text,payable boolean)
language sql stable set search_path='' as $$
select t.charge_code,t.purpose,t.amount_minor,t.currency,
 case when t.charge_code=k.codes[1] then nimena_v3_config.institutional_stage(c.id,c.revision) in ('screening','review')
 else nimena_v3_config.institutional_stage(c.id,c.revision)='conditions' and nimena_v3_config.test_final_list_clear(c.id) end
 from nimena_v3_config.intake_cases c cross join lateral (select nimena_v3_config.classified_test_codes(c.id) as codes) k
 join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code=any(k.codes)
 where c.id=p_case and c.grade in ('student','graduate','associate','corporate','fellow') and c.state='test_ready'
 and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing'))
 and t.currency='NGN' and t.amount_kind='fixed' and t.amount_minor>0
 and (t.charge_code=k.codes[1] or nimena_v3_config.institutional_stage(c.id,c.revision) in ('conditions','active_test'));
$$;
create or replace function nimena_v3_config.payment_test_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c nimena_v3_config.intake_cases%rowtype; a nimena_v3_config.payment_test_attempts%rowtype; t nimena_v3_config.monetary_catalogue%rowtype; d jsonb; em text; code text; items jsonb;
begin
 if op not in ('payment_test_reserve','payment_test_status','detail') then return nimena_v3_config.institutional_dispatch(op,p);end if;
 d:=nimena_v3_config.institutional_dispatch('detail',jsonb_build_object('case_id',p->>'case_id'));
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if c.owner_id is distinct from u or c.grade not in ('student','graduate','associate','corporate','fellow') or c.state<>'test_ready' or d->>'correction_active'='true' then
 if op='detail' then return d;end if;raise exception 'Current owned standard application required';end if;
 if op='detail' then
 select coalesce(jsonb_agg(jsonb_build_object('charge_code',f.charge_code,'purpose',f.purpose,'payable',f.payable,'amount_minor',f.amount_minor,'currency',f.currency,'state',coalesce(z.state,'not_started'),'reference',z.reference) order by f.charge_code),'[]') into items
 from nimena_v3_config.test_fee_options(c.id) f left join lateral
 (select x.state,x.reference from nimena_v3_config.payment_test_attempts x where x.case_id=c.id and x.case_revision=c.revision and x.charge_code=f.charge_code order by x.created_at desc,x.reference desc limit 1) z on true;
 return d||jsonb_build_object('payment_items',items,'payment_test',items->0);
 end if;
 code:=coalesce(nullif(p->>'charge_code',''),case c.grade when 'student' then 'A004' when 'graduate' then 'A003' when 'associate' then 'A005' when 'corporate' then 'A002' when 'fellow' then 'A013' end);
 select * into t from nimena_v3_config.monetary_catalogue where rule_version=c.rule_version
 and charge_code=code and currency='NGN' and amount_kind='fixed' and amount_minor>0
 and exists(select 1 from nimena_v3_config.test_fee_options(c.id) f where f.charge_code=code);
 if not found then if op='detail' then return d;end if;raise exception 'Tariff unavailable';end if;
 select * into a from nimena_v3_config.payment_test_attempts where case_id=c.id and case_revision=c.revision and charge_code=t.charge_code order by created_at desc,reference desc limit 1;
 if (p->>'revision')::int is distinct from c.revision then raise exception 'Stale application';end if;
 if op='payment_test_status' then if a.reference is null or p->>'reference' is distinct from a.reference then raise exception 'Payment unavailable';end if;return to_jsonb(a);end if;
 if not exists(select 1 from nimena_v3_config.test_fee_options(c.id) f where f.charge_code=code and f.payable) then raise exception 'Charge not currently payable';end if;
 if a.state in ('initializing','ready','init_unknown','verified') then return to_jsonb(a)||jsonb_build_object('fresh',false);end if;
 select lower(email) into em from auth.users where id=u and email_confirmed_at is not null and not coalesce(is_anonymous,false);
 if em is null then raise exception 'Verified payer required';end if;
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
 select jsonb_build_object('reference',a.reference,'receipt','TEST-REC-'||substr(a.reference,11),'amount_kobo',a.amount_minor,'currency',a.currency,'grade',c.grade,'description',t.purpose,'case_reference',c.id,'paid_at',a.paid_at,'applicant_name',coalesce(s.content->'payload'->>'name','Not recorded'))
 into r from nimena_v3_config.payment_test_attempts a
 join nimena_v3_config.intake_cases c on c.id=a.case_id
 join nimena_v3_config.intake_snapshots s on s.case_id=a.case_id and s.revision=a.case_revision
 join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code=a.charge_code
 where a.reference=p->>'reference' and a.payer_id=u and c.owner_id=u and a.state='verified' and a.paid_at is not null and a.provider_id is not null and a.currency='NGN' and a.amount_minor=t.amount_minor;
 return r;
end$$;

create function nimena_v3_config.grade_classification_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();c nimena_v3_config.intake_cases%rowtype;x nimena_v3_config.test_grade_classifications%rowtype;d jsonb;
 v nimena_v2.register%rowtype;z nimena_v3_config.test_register%rowtype;src text;src_case uuid;src_grade text;src_number text;initial text;admission text;sub text;rec jsonb;
begin
 if op not in ('detail','institutional_detail','institutional_action') then return nimena_v3_config.cm3_dispatch(op,p);end if;
 if op='institutional_action' and p->>'action' is distinct from 'classify_test_grade' then return nimena_v3_config.cm3_dispatch(op,p);end if;
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if not found then raise exception 'Case unavailable';end if;
 if op in ('detail','institutional_detail') then
 d:=nimena_v3_config.cm3_dispatch(op,p);
 if c.grade not in ('corporate','fellow') or (op='detail' and c.owner_id<>u) then return d;end if;
 select * into x from nimena_v3_config.test_grade_classifications where case_id=c.id and case_revision=c.revision;
 return d||jsonb_build_object('grade_classification',jsonb_build_object('current',nimena_v3_config.classification_current(c.id),'record',case when x.case_id is null then null else to_jsonb(x)-'classified_by' end,'available',op='institutional_detail' and p->>'office'='secretariat' and c.state='test_ready' and nimena_v3_config.institutional_stage(c.id,c.revision)='screening' and x.case_id is null));
 end if;
 if c.grade not in ('corporate','fellow') or c.state<>'test_ready' or (p->>'revision')::int is distinct from c.revision or p->>'office' is distinct from 'secretariat' or auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v3_config.institutional_can(c.id,u,'secretariat') or p->>'conflict_free' is distinct from 'yes'
 or nimena_v3_config.institutional_stage(c.id,c.revision)<>'screening' or exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing')) then raise exception 'Current independent screening required';end if;
 rec:=p->'record';if jsonb_typeof(rec) is distinct from 'object' or not rec @> '{"sandbox_only":true,"source_checked":true}'::jsonb or length(btrim(coalesce(rec->>'authority_reference',''))) not between 3 and 2000 or length(btrim(coalesce(rec->>'reason',''))) not between 3 and 2000 then raise exception 'Register and tariff determination required';end if;
 select * into x from nimena_v3_config.test_grade_classifications where case_id=c.id and case_revision=c.revision;
 if found then raise exception 'Classification already locked for this revision';end if;
 select * into z from nimena_v3_config.test_register where user_id=c.owner_id;
 if found then
 if not nimena_v3_config.test_register_current(z.case_id) then raise exception 'Prior test membership on hold';end if;
 src:='v3_register';src_case:=z.case_id;src_grade:=z.grade;src_number:=z.membership_number;
 else
 select * into v from nimena_v2.register where user_id=c.owner_id;
 if found then
 if not exists(select 1 from nimena_v2.test_access t where t.user_id=c.owner_id and t.enabled) then raise exception 'Approved source register required';end if;
 src:='v2_register';src_case:=v.case_id;src_grade:=v.grade;src_number:=v.membership_number;
 else
 if exists(select 1 from public.user_roles r where r.user_id=c.owner_id and r.role='member' and r.revoked_at is null) then raise exception 'Existing member register missing';end if;
 src:='new';
 end if;
 end if;
 if c.grade='corporate' then
 initial:='A002';sub:='B002';admission:=case when src='new' then 'A007' when src_grade='graduate' then 'A011' when src_grade='associate' then 'A012' end;
 else initial:='A013';admission:=case when src_grade='corporate' then 'A006' end;sub:='B001';end if;
 if admission is null or (src<>'new' and coalesce(btrim(src_number),'')='') then raise exception 'Applicable standard progression not established';end if;
 insert into nimena_v3_config.test_grade_classifications(case_id,case_revision,source_kind,source_case,source_grade,source_number,initial_code,admission_code,subscription_code,classified_by,authority_reference,reason)
 values(c.id,c.revision,src,src_case,src_grade,src_number,initial,admission,sub,u,rec->>'authority_reference',rec->>'reason');
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'test_grade_classification',c.id);
 return jsonb_build_object('id',c.id);
end$$;
revoke all on function nimena_v3_config.classification_current(uuid),nimena_v3_config.classified_test_codes(uuid),nimena_v3_config.grade_classification_dispatch(text,jsonb) from public,anon,authenticated,service_role;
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
 return nimena_v3_config.grade_classification_dispatch(op,p);
end$function$;
commit;
