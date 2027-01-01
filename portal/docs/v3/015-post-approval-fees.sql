-- Staged 015: ordinary new-member sandbox post-approval fee catalogue.
-- Full-year subscription is a test assumption, not live proration authority.
begin;
create function nimena_v3_config.test_final_list_clear(p_case uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.intake_cases c
 join nimena_v3_config.final_lists l on l.case_id=c.id and l.case_revision=c.revision
 join nimena_v3_config.institutional_events v on v.case_id=c.id and v.case_revision=c.revision and v.action='approve_list' and v.office='council_chair' and v.to_stage='conditions'
 where c.id=p_case and c.state='test_ready' and v.record->>'list_id'=l.id::text and v.record->'exact_contents'=l.content
 and v.record->>'prior_event'=l.council_event::text
 and nimena_v3_config.institutional_gates(c.id) @> '{"policy":true,"initial_finance":true,"sponsorship_or_nomination":true,"evidence":true,"professional":true,"cm3_independent":true,"revision_current":true}'::jsonb);
$$;
create function nimena_v3_config.test_fee_options(p_case uuid)
returns table(charge_code text,purpose text,amount_minor bigint,currency text,payable boolean)
language sql stable set search_path='' as $$
select t.charge_code,t.purpose,t.amount_minor,t.currency,
 case when t.charge_code in ('A003','A004','A005') then nimena_v3_config.institutional_stage(c.id,c.revision) in ('screening','review')
 else nimena_v3_config.institutional_stage(c.id,c.revision)='conditions' and nimena_v3_config.test_final_list_clear(c.id) end
 from nimena_v3_config.intake_cases c join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.basis=c.grade
 where c.id=p_case and c.grade in ('student','graduate','associate') and c.state='test_ready'
 and not exists(select 1 from nimena_v3_config.correction_requests q where q.case_id=c.id and q.state in ('requested','editing'))
 and t.currency='NGN' and t.amount_kind='fixed' and t.amount_minor>0
 and (t.charge_code=case c.grade when 'student' then 'A004' when 'graduate' then 'A003' when 'associate' then 'A005' end
 or (nimena_v3_config.institutional_stage(c.id,c.revision) in ('conditions','active_test') and
 t.charge_code in (case c.grade when 'student' then 'A009' when 'graduate' then 'A008' when 'associate' then 'A010' end,
 case c.grade when 'student' then 'B005' when 'graduate' then 'B003' when 'associate' then 'B004' end)));
$$;
revoke all on function nimena_v3_config.test_final_list_clear(uuid),nimena_v3_config.test_fee_options(uuid) from public,anon,authenticated,service_role;
create or replace function nimena_v3_config.payment_test_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c nimena_v3_config.intake_cases%rowtype; a nimena_v3_config.payment_test_attempts%rowtype; t nimena_v3_config.monetary_catalogue%rowtype; d jsonb; em text; code text; items jsonb;
begin
 if op not in ('payment_test_reserve','payment_test_status','detail') then return nimena_v3_config.institutional_dispatch(op,p);end if;
 d:=nimena_v3_config.institutional_dispatch('detail',jsonb_build_object('case_id',p->>'case_id'));
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if c.owner_id is distinct from u or c.grade not in ('student','graduate','associate') or c.state<>'test_ready' or d->>'correction_active'='true' then
 if op='detail' then return d;end if;raise exception 'Current owned standard application required';end if;
 if op='detail' then
 select coalesce(jsonb_agg(jsonb_build_object('charge_code',f.charge_code,'purpose',f.purpose,'payable',f.payable,'amount_minor',f.amount_minor,'currency',f.currency,'state',coalesce(z.state,'not_started'),'reference',z.reference) order by f.charge_code),'[]') into items
 from nimena_v3_config.test_fee_options(c.id) f left join lateral
 (select x.state,x.reference from nimena_v3_config.payment_test_attempts x where x.case_id=c.id and x.case_revision=c.revision and x.charge_code=f.charge_code order by x.created_at desc,x.reference desc limit 1) z on true;
 return d||jsonb_build_object('payment_items',items,'payment_test',items->0);
 end if;
 code:=coalesce(nullif(p->>'charge_code',''),case c.grade when 'student' then 'A004' when 'graduate' then 'A003' when 'associate' then 'A005' end);
 select * into t from nimena_v3_config.monetary_catalogue where rule_version=c.rule_version and basis=c.grade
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

commit;
