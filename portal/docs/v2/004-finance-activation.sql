-- Private activation and finance services; no live payments or credentials.
create table nimena_v2.register (
 user_id uuid primary key references auth.users(id), membership_number text not null unique,
 grade text not null, case_id uuid not null unique references nimena_v2.cases(id),
 effective_date date not null, approved_at timestamptz not null, activated_at timestamptz not null default now()
);
create table nimena_v2.recognition (
 case_id uuid primary key references nimena_v2.cases(id), version integer not null,
 event_reference text not null, event_date date not null, completed_at timestamptz,
 recorded_by uuid not null references auth.users(id), foreign key(case_id,version) references nimena_v2.versions(case_id,version)
);
alter table nimena_v2.register enable row level security;
alter table nimena_v2.recognition enable row level security;
revoke all on nimena_v2.register,nimena_v2.recognition from public,anon,authenticated;
create function nimena_v2.create_invoice(p_case uuid,p_tariff uuid,p_payer uuid,p_authority text) returns uuid
language plpgsql set search_path='' as $$
declare actor uuid:=nimena_v2.require_office('finance'); c nimena_v2.cases%rowtype; t nimena_v2.tariffs%rowtype; result_id uuid;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found then raise exception 'Case unavailable'; end if;
 perform nimena_v2.check_case_actor(c.id,actor);
 select * into t from nimena_v2.tariffs where id=p_tariff and enabled and effective_from<=current_date and grade=c.grade;
 if not found then raise exception 'Authorized tariff required'; end if;
 if (t.timing='initial' and (c.stage<>'draft' or c.grade='honorary')) or (t.timing='post_approval' and c.stage<>'conditions') then raise exception 'Incorrect invoice stage'; end if;
 if p_payer is null or length(btrim(coalesce(p_authority,'')))=0 then raise exception 'Payer authority required'; end if;
 if c.grade='honorary' and t.amount_kobo<250000000 then raise exception 'Honorary minimum tariff'; end if;
 insert into nimena_v2.invoices(case_id,tariff_id,payer_id,payer_authority,amount_kobo) values(c.id,t.id,p_payer,p_authority,t.amount_kobo) returning id into result_id;
 return result_id;
end $$;
create function nimena_v2.activate(p_case uuid,p_version integer,p_note text,p_conflict_free boolean) returns text
language plpgsql set search_path='' as $$
declare actor uuid:=nimena_v2.require_office('secretariat'); c nimena_v2.cases%rowtype; l nimena_v2.final_lists%rowtype; number text; e bigint; k text; effective date;
begin
 if p_conflict_free is distinct from true or length(btrim(coalesce(p_note,''))) not between 3 and 2000 then raise exception 'Reason and conflict declaration required'; end if;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'conditions' or c.version<>p_version or c.applicant_id is null then raise exception 'Current approved case with linked account required'; end if;
 perform nimena_v2.check_case_actor(c.id,actor);
 perform nimena_v2.check_review_gates(c.id,c.version);
 select fl.* into l from nimena_v2.final_lists fl join nimena_v2.final_list_items i on i.list_id=fl.id join nimena_v2.council_decisions d on d.id=i.decision_id and d.case_id=i.case_id and d.version=i.case_version where i.case_id=c.id and i.case_version=c.version and i.approved_grade=c.grade and i.approved_route=c.route and fl.approved_at is not null and fl.content_digest=encode(sha256(convert_to(fl.content::text,'UTF8')),'hex') and d.outcome in ('approved','approved_with_conditions') order by fl.approved_at desc limit 1;
 if not found then raise exception 'Locked final list required'; end if;
 foreach k in array array['council','final_finance','conditions'] loop
 if not nimena_v2.has_clearance(c.id,c.version,k) then raise exception 'Missing clearance: %',k; end if;
 end loop;
 if exists(select 1 from nimena_v2.invoices where case_id=c.id and (state not in ('confirmed','waived') or verified_at is null or authority is null)) then raise exception 'Unsettled invoice'; end if;
 if exists(select 1 from nimena_v2.tariffs t where t.grade=c.grade and t.enabled and t.effective_from<=current_date and not exists(select 1 from nimena_v2.invoices i where i.case_id=c.id and i.tariff_id=t.id and i.amount_kobo=t.amount_kobo and i.state in ('confirmed','waived') and i.verified_at is not null and i.authority is not null)) then raise exception 'Required tariff unsettled'; end if;
 if c.grade in ('fellow','honorary') and not nimena_v2.has_clearance(c.id,c.version,'recognition') then raise exception 'Recognition policy clearance required'; end if;
 select (details->>'effective_date')::date into effective from nimena_v2.clearances where case_id=c.id and version=c.version and kind='conditions';
 if effective is null or effective>current_date then raise exception 'Effective date not reached'; end if;
 insert into nimena_v2.register(user_id,membership_number,grade,case_id,effective_date,approved_at) values(c.applicant_id,'TEST-V2-'||upper(replace(gen_random_uuid()::text,'-','')),c.grade,c.id,effective,l.approved_at)
 on conflict(user_id) do update set grade=excluded.grade,case_id=excluded.case_id,effective_date=excluded.effective_date,approved_at=excluded.approved_at,activated_at=now() returning membership_number into number;
 update nimena_v2.cases set stage='active' where id=c.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'secretariat','activate','conditions','active',btrim(p_note),jsonb_build_object('list_id',l.id,'test_only',true,'membership_number',number)) returning id into e;
 insert into nimena_v2.outbox(event_id,recipient_id,kind) values(e,c.applicant_id,'membership_activated');
 return number;
end $$;
revoke all on all functions in schema nimena_v2 from public,anon,authenticated;
-- No bridge to legacy roles: test records must not unlock official membership.
