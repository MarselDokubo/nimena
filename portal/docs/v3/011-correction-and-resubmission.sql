-- Staged: revision-specific reviewer requests; preserves all submitted records.
begin;
create table nimena_v3_config.correction_requests(
 id uuid primary key default gen_random_uuid(),case_id uuid not null,requested_revision integer not null,
 reviewer_id uuid not null references auth.users(id),reason text not null check(length(btrim(reason)) between 1 and 4000),
 state text not null default 'requested' check(state in ('requested','editing','resubmitted')),
 requested_at timestamptz not null default now(),opened_revision integer,resubmitted_revision integer,
 opened_at timestamptz,resubmitted_at timestamptz,
 foreign key(case_id,requested_revision) references nimena_v3_config.intake_snapshots(case_id,revision),
 foreign key(case_id,opened_revision) references nimena_v3_config.intake_snapshots(case_id,revision),
 foreign key(case_id,resubmitted_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create unique index v3_one_open_correction on nimena_v3_config.correction_requests(case_id) where state in ('requested','editing');
alter table nimena_v3_config.correction_requests enable row level security;
revoke all on nimena_v3_config.correction_requests from public,anon,authenticated,service_role;
create function nimena_v3_config.correction_dispatch(op text,p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); c nimena_v3_config.intake_cases%rowtype; req nimena_v3_config.correction_requests%rowtype;
 d jsonb; result jsonb; own boolean; assigned boolean; cid uuid; rid uuid; reason text;
begin
 if op in ('catalog','create','respond') then return nimena_v3_config.phase3(op,p);end if;
 -- Existing phase3 performs verified actor, case ownership, reviewer body, assignment and MFA checks;
 -- it also locks the case. All subsequent state changes use that same transaction.
 cid:=(p->>'case_id')::uuid;
 d:=nimena_v3_config.phase3('detail',jsonb_build_object('case_id',cid));
 select * into strict c from nimena_v3_config.intake_cases where id=cid for update;
 own:=c.owner_id=u;
 assigned:=not own and coalesce((d->>'assigned')::boolean,false) and auth.jwt()->>'aal'='aal2';
 select * into req from nimena_v3_config.correction_requests where case_id=cid and state in ('requested','editing') for update;
 if op='detail' then
  if assigned and c.state='draft' and req.state='editing' then
   -- Reviewers see the immutable previously submitted revision, never the applicant's unsubmitted changes.
   d:=jsonb_set(d,'{case}',(select content from nimena_v3_config.intake_snapshots where case_id=cid and revision=req.requested_revision));
  end if;
  return d||jsonb_build_object('corrections',(select coalesce(jsonb_agg(to_jsonb(x)-'reviewer_id' order by x.requested_at desc),'[]'::jsonb) from nimena_v3_config.correction_requests x where x.case_id=cid),'correction_active',req.id is not null);
 end if;
 if op in ('request_correction','open_correction') then
  if (p->>'revision')::int is distinct from c.revision then raise exception 'Stale revision';end if;
  if op='request_correction' then
   reason:=btrim(p->>'reason');
   if not assigned or c.state<>'test_ready' or req.id is not null or p->>'conflict_free' is distinct from 'yes' or coalesce(length(reason),0) not between 1 and 4000 then raise exception 'Correction request not permitted';end if;
   insert into nimena_v3_config.correction_requests(case_id,requested_revision,reviewer_id,reason) values(cid,c.revision,u,reason) returning id into rid;
   -- Invalidate active invitations immediately: a response must relate to a stable application revision.
   update nimena_v3_config.benefactor_requests set state='revoked' where case_id=cid and state in ('pending','confirmed');
  else
   if not own or c.state<>'test_ready' or req.state is distinct from 'requested' then raise exception 'Correction unavailable';end if;
   update nimena_v3_config.intake_cases set state='draft',revision=revision+1,payload=payload-'declaration',updated_at=now() where id=cid returning * into c;
   insert into nimena_v3_config.intake_snapshots values(c.id,c.revision,to_jsonb(c),now());
   update nimena_v3_config.correction_requests set state='editing',opened_revision=c.revision,opened_at=now() where id=req.id;
   rid:=req.id;
  end if;
  insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,rid);
  return jsonb_build_object('id',rid,'case',to_jsonb(c));
 end if;
 -- A request pauses assessment, support requests and other review actions until a corrected submission is locked.
 if req.id is not null and not(own and req.state='editing' and op in ('save','ready')) then
  raise exception 'Correction in progress; resubmission required';end if;
 result:=nimena_v3_config.phase3(op,p);
 if op='ready' and own and req.state='editing' and result->'case'->>'state'='test_ready' and not(result?'errors') then
  update nimena_v3_config.correction_requests set state='resubmitted',resubmitted_revision=(result->'case'->>'revision')::int,resubmitted_at=now() where id=req.id;
  insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'correction_resubmitted',req.id);
 end if;
 return result;
end$$;
revoke all on function nimena_v3_config.correction_dispatch(text,jsonb) from public,anon,authenticated,service_role;
-- Retain the existing shared database identity boundary.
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
 return nimena_v3_config.correction_dispatch(op,p);
end$function$;
commit;
