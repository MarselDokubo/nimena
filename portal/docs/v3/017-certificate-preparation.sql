-- Staged certificate preparation; no signature service or official issuance.
begin;
create table nimena_v3_config.test_certificate_drafts(
 id uuid primary key default gen_random_uuid(),register_id uuid not null references nimena_v3_config.test_register(id),
 case_id uuid not null,case_revision integer not null,version integer not null check(version>0),
 template_id uuid not null references nimena_v2.certificate_templates(id),template_snapshot jsonb not null,register_snapshot jsonb not null,
 state text not null default 'awaiting_render' check(state in ('awaiting_render','returned')),
 prepared_by uuid not null references auth.users(id),prepared_at timestamptz not null default now(),
 unique(register_id,version),foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create unique index v3_one_pending_certificate on nimena_v3_config.test_certificate_drafts(register_id) where state='awaiting_render';
create table nimena_v3_config.test_certificate_events(
 id uuid primary key default gen_random_uuid(),draft_id uuid not null references nimena_v3_config.test_certificate_drafts(id),
 actor_id uuid not null references auth.users(id),action text not null check(action in ('prepared','returned')),
 reason text not null,recorded_at timestamptz not null default now());
do $$declare t text;begin foreach t in array array['test_certificate_drafts','test_certificate_events'] loop
 execute format('alter table nimena_v3_config.%I enable row level security',t);
 execute format('revoke all on nimena_v3_config.%I from public,anon,authenticated,service_role',t);end loop;end$$;
create function nimena_v3_config.certificate_template_ready(p_template uuid,p_grade text) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v2.certificate_templates t where t.id=p_template and t.grade=p_grade
 and t.approved_at is not null and t.approved_by is not null and length(btrim(coalesce(t.approval_reference,'')))>2
 and t.logo_digest~'^[0-9a-fA-F]{64}$' and t.accent_hex~'^#[0-9a-fA-F]{6}$' and t.signature_green_hex~'^#[0-9a-fA-F]{6}$'
 and jsonb_typeof(t.font_manifest)='object' and t.font_manifest<>'{}'::jsonb);
$$;
create function nimena_v3_config.certificate_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();ar text;office_name text;c nimena_v3_config.intake_cases%rowtype;r nimena_v3_config.test_register%rowtype;
 t nimena_v2.certificate_templates%rowtype;z nimena_v3_config.test_certificate_drafts%rowtype;eid uuid;why text;v integer;
begin
 if op not in ('certificate_queue','certificate_detail','certificate_prepare','certificate_return') then return nimena_v3_config.post_approval_dispatch(op,p);end if;
 select a.role into ar from nimena_v3_config.actors a where a.user_id=u and a.enabled;
 office_name:=p->>'office';
 if ar is null or ar not in ('officer','reviewer') or auth.jwt()->>'aal' is distinct from 'aal2' or office_name is null or office_name not in ('secretariat','national_chair') or not nimena_v3_config.office_current(u,office_name) then raise exception 'Certificate office MFA required';end if;
 if op='certificate_queue' then
 return coalesce((select jsonb_agg(jsonb_build_object('case_id',m.case_id,'revision',m.case_revision,'name',m.name,'grade',m.grade,'number',m.membership_number,'current',nimena_v3_config.test_register_current(m.case_id),'draft_count',(select count(*) from nimena_v3_config.test_certificate_drafts x where x.register_id=m.id)) order by m.activated_at desc)
 from nimena_v3_config.test_register m where nimena_v3_config.institutional_can(m.case_id,u,office_name)),'[]');end if;
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if not found or not nimena_v3_config.institutional_can(c.id,u,office_name) then raise exception 'Assigned certificate case required';end if;
 select * into r from nimena_v3_config.test_register where case_id=c.id and case_revision=c.revision;
 if not found then raise exception 'Test register unavailable';end if;
 if op='certificate_detail' then
 return jsonb_build_object('case_id',c.id,'revision',c.revision,'office',office_name,'name',r.name,'grade',r.grade,'number',r.membership_number,'effective_date',r.effective_date,
 'current',nimena_v3_config.test_register_current(c.id),'signing_enabled',false,'release_enabled',false,
 'templates',(select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'version',x.version,'wording',x.wording,'approved',x.approved_at is not null,'ready',nimena_v3_config.certificate_template_ready(x.id,r.grade)) order by x.version desc),'[]') from nimena_v2.certificate_templates x where x.grade=r.grade),
 'drafts',(select coalesce(jsonb_agg(to_jsonb(x)-'prepared_by' order by x.version desc),'[]') from nimena_v3_config.test_certificate_drafts x where x.register_id=r.id),
 'events',(select coalesce(jsonb_agg(jsonb_build_object('draft_id',e.draft_id,'action',e.action,'reason',e.reason,'recorded_at',e.recorded_at) order by e.recorded_at),'[]') from nimena_v3_config.test_certificate_events e join nimena_v3_config.test_certificate_drafts x on x.id=e.draft_id where x.register_id=r.id));
 end if;
 if (p->>'revision')::int is distinct from c.revision or p->>'conflict_free' is distinct from 'yes' then raise exception 'Stale revision or conflict';end if;
 why:=btrim(coalesce(p->>'reason',''));if length(why) not between 3 and 2000 then raise exception 'Reason required';end if;
 if op='certificate_prepare' then
 if office_name<>'secretariat' or not nimena_v3_config.test_register_current(c.id) or not nimena_v3_config.certificate_template_ready((p->>'template_id')::uuid,r.grade) then raise exception 'Current register and approved template assets required';end if;
 select * into t from nimena_v2.certificate_templates where id=(p->>'template_id')::uuid for share;
 select * into z from nimena_v3_config.test_certificate_drafts where register_id=r.id and state='awaiting_render';
 if found then if z.template_id=t.id then return jsonb_build_object('id',z.id);end if;raise exception 'Return existing draft before changing template';end if;
 select coalesce(max(x.version),0)+1 into v from nimena_v3_config.test_certificate_drafts x where x.register_id=r.id;
 insert into nimena_v3_config.test_certificate_drafts(register_id,case_id,case_revision,version,template_id,template_snapshot,register_snapshot,prepared_by)
 values(r.id,c.id,c.revision,v,t.id,jsonb_build_object('id',t.id,'version',t.version,'wording',t.wording,'approval_reference',t.approval_reference,'logo_digest',t.logo_digest,'accent_hex',t.accent_hex,'signature_green_hex',t.signature_green_hex,'font_manifest',t.font_manifest),
 jsonb_build_object('register_id',r.id,'name',r.name,'grade',r.grade,'membership_number',r.membership_number,'effective_date',r.effective_date,'list_id',r.list_id,'test_only',true),u) returning id into eid;
 insert into nimena_v3_config.test_certificate_events(draft_id,actor_id,action,reason) values(eid,u,'prepared',why);
 else
 if office_name<>'national_chair' then raise exception 'National Chairman certificate queue required';end if;
 select * into z from nimena_v3_config.test_certificate_drafts where id=(p->>'draft_id')::uuid and register_id=r.id and state='awaiting_render' for update;
 if not found or z.prepared_by=u or (p->>'version')::int is distinct from z.version then raise exception 'Exact independent draft review required';end if;
 update nimena_v3_config.test_certificate_drafts set state='returned' where id=z.id;
 eid:=z.id;insert into nimena_v3_config.test_certificate_events(draft_id,actor_id,action,reason) values(eid,u,'returned',why);
 end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,eid);
 return jsonb_build_object('id',eid,'signing_enabled',false,'release_enabled',false);
end$$;
revoke all on function nimena_v3_config.certificate_template_ready(uuid,text),nimena_v3_config.certificate_dispatch(text,jsonb) from public,anon,authenticated,service_role;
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
 return nimena_v3_config.certificate_dispatch(op,p);
end$function$;
commit;
