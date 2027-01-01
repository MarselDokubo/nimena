-- Staged 028: exact immutable test PDF and separate Ed25519 endorsement.
-- Only a TEST specimen can be rendered by the current renderer. No official credential release.
begin;
alter table nimena_v3_config.test_certificate_drafts alter column register_id drop not null,
 add column honorary_register_id uuid references nimena_v3_config.test_honorary_register(id),
 add constraint v3_certificate_register_exclusive check((register_id is null)<>(honorary_register_id is null)),
 add constraint v3_honorary_certificate_version unique(honorary_register_id,version);
alter table nimena_v3_config.test_certificate_drafts drop constraint test_certificate_drafts_state_check,
 add constraint test_certificate_drafts_state_check check(state in ('awaiting_render','returned','superseded','endorsed_test'));
create unique index v3_honorary_pending_certificate on nimena_v3_config.test_certificate_drafts(honorary_register_id) where state='awaiting_render';
alter table nimena_v3_config.test_certificate_events drop constraint test_certificate_events_action_check,
 add constraint test_certificate_events_action_check check(action in ('prepared','returned','superseded','rendered_test','endorsed_test','downloaded_test'));
create table nimena_v3_config.test_certificate_artifacts(
 draft_id uuid primary key references nimena_v3_config.test_certificate_drafts(id),
 pdf_base64 text not null check(length(pdf_base64) between 100 and 1000000),sha256 text not null check(sha256~'^[a-f0-9]{64}$'),
 rendered_by uuid not null references auth.users(id),rendered_at timestamptz not null default now(),
 manifest text,signature_base64 text,key_id text,signer_id uuid references auth.users(id),endorsed_at timestamptz,
 check((manifest is null and signature_base64 is null and key_id is null and signer_id is null and endorsed_at is null)
 or (manifest is not null and signature_base64 is not null and key_id is not null and signer_id is not null and endorsed_at is not null)));
create table nimena_v3_config.test_certificate_tickets(
 id uuid primary key default gen_random_uuid(),draft_id uuid not null references nimena_v3_config.test_certificate_drafts(id),
 actor_id uuid not null references auth.users(id),operation text not null check(operation in ('render','endorse')),
 digest text,reason text not null,created_at timestamptz not null default now(),expires_at timestamptz not null default now()+interval '2 minutes',consumed_at timestamptz);
alter table nimena_v3_config.test_certificate_artifacts enable row level security;
alter table nimena_v3_config.test_certificate_tickets enable row level security;
revoke all on nimena_v3_config.test_certificate_artifacts,nimena_v3_config.test_certificate_tickets from public,anon,authenticated,service_role;
create function nimena_v3_config.test_certificate_register(p_case uuid) returns jsonb language plpgsql stable set search_path='' as $$
declare r nimena_v3_config.test_register%rowtype;h nimena_v3_config.test_honorary_register%rowtype;c nimena_v3_config.intake_cases%rowtype;
begin
 select * into c from nimena_v3_config.intake_cases where id=p_case;if not found then return null;end if;
 if c.grade='honorary' then
 select * into h from nimena_v3_config.test_honorary_register where case_id=c.id and case_revision=c.revision;
 if not found then return null;end if;
 return jsonb_build_object('id',h.id,'honorary',true,'name',h.nominee_name,'grade','honorary','number','TEST-HONORARY-'||upper(substr(replace(h.id::text,'-',''),1,12)),'effective_date',h.effective_date,'list_id',h.list_id,
 'current',nimena_v3_config.institutional_stage(c.id,c.revision)='active_test' and nimena_v3_config.test_finance_current(c.id)
 and exists(select 1 from nimena_v3_config.test_finance_reconciliations f where f.id=h.finance_id and f.payments=nimena_v3_config.test_payment_packet(c.id)));
 end if;
 select * into r from nimena_v3_config.test_register where case_id=c.id and case_revision=c.revision;
 if not found then return null;end if;
 return jsonb_build_object('id',r.id,'honorary',false,'name',r.name,'grade',r.grade,'number',r.membership_number,'effective_date',r.effective_date,'list_id',r.list_id,'current',nimena_v3_config.test_register_current(c.id));
end$$;
create function nimena_v3_config.test_certificate_current(p_draft uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from nimena_v3_config.test_certificate_drafts z
 join nimena_v3_config.intake_cases c on c.id=z.case_id and c.revision=z.case_revision
 join nimena_v2.certificate_templates t on t.id=z.template_id
 cross join lateral (select nimena_v3_config.test_certificate_register(c.id) as r) v
 where z.id=p_draft and z.state in ('awaiting_render','endorsed_test') and v.r->>'current'='true'
 and coalesce(z.register_id,z.honorary_register_id)::text=v.r->>'id'
 and z.register_snapshot->>'name'=v.r->>'name' and z.register_snapshot->>'grade'=v.r->>'grade'
 and z.register_snapshot->>'membership_number'=v.r->>'number' and z.register_snapshot->>'effective_date'=v.r->>'effective_date' and z.register_snapshot->>'list_id'=v.r->>'list_id'
 and nimena_v3_config.certificate_template_ready(t.id,c.grade)
 and z.template_snapshot=jsonb_build_object('id',t.id,'version',t.version,'wording',t.wording,'approval_reference',t.approval_reference,'logo_digest',t.logo_digest,'accent_hex',t.accent_hex,'signature_green_hex',t.signature_green_hex,'font_manifest',t.font_manifest));
$$;
create function nimena_v3_config.test_certificate_actor(p_case uuid,p_user uuid,p_office text) returns boolean language sql stable set search_path='' as $$
select nimena_v3_config.institutional_can(p_case,p_user,p_office) and exists(select 1 from nimena_v3_config.actors a join auth.users u on u.id=a.user_id
 where a.user_id=p_user and a.enabled and a.role in ('officer','reviewer') and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now()));
$$;
create or replace function nimena_v3_config.certificate_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();office_name text:=p->>'office';c nimena_v3_config.intake_cases%rowtype;r jsonb;t nimena_v2.certificate_templates%rowtype;z nimena_v3_config.test_certificate_drafts%rowtype;eid uuid;why text;v int;rid uuid;
begin
 if op not in ('certificate_queue','certificate_detail','certificate_prepare','certificate_return') then return nimena_v3_config.post_approval_dispatch(op,p);end if;
 if auth.jwt()->>'aal' is distinct from 'aal2' or coalesce(office_name,'') not in ('secretariat','national_chair') or not nimena_v3_config.office_current(u,office_name) then raise exception 'Current assigned certificate office MFA required';end if;
 if op='certificate_queue' then
 return coalesce((select jsonb_agg(jsonb_build_object('case_id',q.id,'revision',q.revision,'name',k.r->>'name','grade',q.grade,'number',k.r->>'number','current',(k.r->>'current')::boolean,'draft_count',(select count(*) from nimena_v3_config.test_certificate_drafts x where x.case_id=q.id)) order by q.created_at desc)
 from nimena_v3_config.intake_cases q cross join lateral (select nimena_v3_config.test_certificate_register(q.id) as r) k
 where k.r is not null and nimena_v3_config.test_certificate_actor(q.id,u,office_name)),'[]');end if;
 select * into c from nimena_v3_config.intake_cases where id=(p->>'case_id')::uuid for update;
 if not found or not nimena_v3_config.test_certificate_actor(c.id,u,office_name) then raise exception 'Assigned certificate case required';end if;
 r:=nimena_v3_config.test_certificate_register(c.id);if r is null then raise exception 'Test register unavailable';end if;rid:=(r->>'id')::uuid;
 if op='certificate_detail' then
 return jsonb_build_object('case_id',c.id,'revision',c.revision,'office',office_name,'name',r->>'name','grade',c.grade,'number',r->>'number','effective_date',r->>'effective_date',
 'current',(r->>'current')::boolean,'signing_enabled',false,'release_enabled',false,
 'templates',(select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'version',x.version,'wording',x.wording,'approved',x.approved_at is not null,'ready',nimena_v3_config.certificate_template_ready(x.id,c.grade)) order by x.version desc),'[]') from nimena_v2.certificate_templates x where x.grade=c.grade),
 'drafts',(select coalesce(jsonb_agg((to_jsonb(x)-'prepared_by')||jsonb_build_object('artifact',case when a.draft_id is null then null else jsonb_build_object('sha256',a.sha256,'rendered_at',a.rendered_at,'endorsed_at',a.endorsed_at,'key_id',a.key_id,'current',nimena_v3_config.test_certificate_current(x.id)) end) order by x.version desc),'[]') from nimena_v3_config.test_certificate_drafts x left join nimena_v3_config.test_certificate_artifacts a on a.draft_id=x.id where x.case_id=c.id),
 'events',(select coalesce(jsonb_agg(jsonb_build_object('draft_id',e.draft_id,'action',e.action,'reason',e.reason,'recorded_at',e.recorded_at) order by e.recorded_at),'[]') from nimena_v3_config.test_certificate_events e join nimena_v3_config.test_certificate_drafts x on x.id=e.draft_id where x.case_id=c.id));
 end if;
 if (p->>'revision')::int is distinct from c.revision or p->>'conflict_free' is distinct from 'yes' then raise exception 'Stale revision or conflict';end if;
 why:=btrim(coalesce(p->>'reason',''));if length(why) not between 3 and 2000 then raise exception 'Reason required';end if;
 if op='certificate_prepare' then
 if office_name<>'secretariat' or r->>'current' is distinct from 'true' or not nimena_v3_config.certificate_template_ready((p->>'template_id')::uuid,c.grade) then raise exception 'Current register and approved template record required';end if;
 if exists(select 1 from nimena_v3_config.test_certificate_drafts x where x.case_id=c.id and x.state in ('awaiting_render','endorsed_test')) then raise exception 'Return or supersede the existing exact version first';end if;
 select * into t from nimena_v2.certificate_templates where id=(p->>'template_id')::uuid for share;
 select coalesce(max(x.version),0)+1 into v from nimena_v3_config.test_certificate_drafts x where x.register_id=rid or x.honorary_register_id=rid;
 insert into nimena_v3_config.test_certificate_drafts(register_id,honorary_register_id,case_id,case_revision,version,template_id,template_snapshot,register_snapshot,prepared_by)
 values(case when c.grade<>'honorary' then rid end,case when c.grade='honorary' then rid end,c.id,c.revision,v,t.id,
 jsonb_build_object('id',t.id,'version',t.version,'wording',t.wording,'approval_reference',t.approval_reference,'logo_digest',t.logo_digest,'accent_hex',t.accent_hex,'signature_green_hex',t.signature_green_hex,'font_manifest',t.font_manifest),
 jsonb_build_object('register_id',rid,'name',r->>'name','grade',c.grade,'membership_number',r->>'number','effective_date',r->>'effective_date','list_id',r->>'list_id','test_only',true),u) returning id into eid;
 insert into nimena_v3_config.test_certificate_events(draft_id,actor_id,action,reason) values(eid,u,'prepared',why);
 else
 if office_name<>'national_chair' then raise exception 'National Chairman certificate queue required';end if;
 select * into z from nimena_v3_config.test_certificate_drafts where id=(p->>'draft_id')::uuid and case_id=c.id and state in ('awaiting_render','endorsed_test') for update;
 if not found or z.prepared_by=u or (p->>'version')::int is distinct from z.version then raise exception 'Exact independent draft review required';end if;
 update nimena_v3_config.test_certificate_drafts set state=case when z.state='endorsed_test' then 'superseded' else 'returned' end where id=z.id;
 eid:=z.id;insert into nimena_v3_config.test_certificate_events(draft_id,actor_id,action,reason) values(eid,u,case when z.state='endorsed_test' then 'superseded' else 'returned' end,why);
 end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,eid);
 return jsonb_build_object('id',eid,'signing_enabled',false,'release_enabled',false);
end$$;
create function nimena_v3_config.certificate_artifact_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();z nimena_v3_config.test_certificate_drafts%rowtype;a nimena_v3_config.test_certificate_artifacts%rowtype;c nimena_v3_config.intake_cases%rowtype;
 office_name text;kind text;ticket nimena_v3_config.test_certificate_tickets%rowtype;why text;
begin
 if op='certificate_member_list' then
 return coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'version',d.version,'sha256',x.sha256,'endorsed_at',x.endorsed_at) order by d.version desc) from nimena_v3_config.test_certificate_drafts d join nimena_v3_config.test_certificate_artifacts x on x.draft_id=d.id join nimena_v3_config.intake_cases q on q.id=d.case_id where q.owner_id=u and q.id=(p->>'case_id')::uuid and q.grade<>'honorary' and d.state='endorsed_test' and x.signature_base64 is not null and nimena_v3_config.test_certificate_current(d.id)),'[]');
 end if;
 if op not in ('certificate_artifact_authorize','certificate_artifact_read') then return nimena_v3_config.honorary_conferral_dispatch(op,p);end if;
 select * into z from nimena_v3_config.test_certificate_drafts where id=(p->>'draft_id')::uuid;
 if not found then raise exception 'Artifact unavailable';end if;
 select * into c from nimena_v3_config.intake_cases where id=z.case_id for update;
 select * into z from nimena_v3_config.test_certificate_drafts where id=z.id for update;
 select * into a from nimena_v3_config.test_certificate_artifacts where draft_id=z.id;
 if op='certificate_artifact_read' then
 if a.draft_id is null then raise exception 'Artifact unavailable';end if;
 if not coalesce((auth.jwt()->>'aal'='aal2' and (nimena_v3_config.test_certificate_actor(c.id,u,'secretariat') or nimena_v3_config.test_certificate_actor(c.id,u,'national_chair'))),false)
 and not (c.owner_id=u and c.grade<>'honorary' and z.state='endorsed_test' and a.signature_base64 is not null and nimena_v3_config.test_certificate_current(z.id)) then raise exception 'Artifact unavailable';end if;
 return to_jsonb(a)||jsonb_build_object('state',z.state,'current',nimena_v3_config.test_certificate_current(z.id),'version',z.version,'case_revision',z.case_revision,'case_id',z.case_id);
 end if;
 if auth.jwt()->>'aal' is distinct from 'aal2' or (p->>'revision')::int is distinct from c.revision or (p->>'version')::int is distinct from z.version or z.state<>'awaiting_render' or not nimena_v3_config.test_certificate_current(z.id) or p->>'conflict_free' is distinct from 'yes' then raise exception 'Exact current independent review required';end if;
 kind:=p->>'operation';why:=btrim(coalesce(p->>'reason',''));
 if length(why) not between 3 and 2000 or coalesce(kind,'') not in ('render','endorse') then raise exception 'Reason and operation required';end if;
 office_name:=case kind when 'render' then 'secretariat' else 'national_chair' end;
 if not nimena_v3_config.test_certificate_actor(c.id,u,office_name) then raise exception 'Assigned office required';end if;
 if kind='render' and a.draft_id is not null then raise exception 'Artifact already exists';end if;
 if kind='endorse' and (a.draft_id is null or a.manifest is not null or a.rendered_by=u or z.prepared_by=u or p->>'digest' is distinct from a.sha256 or p->>'reviewed_exact' is distinct from 'yes') then raise exception 'Exact artifact and separate Chairman review required';end if;
 insert into nimena_v3_config.test_certificate_tickets(draft_id,actor_id,operation,digest,reason) values(z.id,u,kind,a.sha256,why) returning * into ticket;
 return jsonb_build_object('ticket',ticket.id,'actor',u,'draft_id',z.id,'case_id',c.id,'revision',z.case_revision,'version',z.version,'snapshot',z.register_snapshot,'digest',a.sha256,'pdf_base64',case when kind='endorse' then a.pdf_base64 end,'issued_at',ticket.created_at);
end$$;
create function nimena_v3_config.certificate_artifact_finish(p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare k nimena_v3_config.test_certificate_tickets%rowtype;z nimena_v3_config.test_certificate_drafts%rowtype;a nimena_v3_config.test_certificate_artifacts%rowtype;c nimena_v3_config.intake_cases%rowtype;raw bytea;m jsonb;office_name text;
begin
 select * into k from nimena_v3_config.test_certificate_tickets where id=(p->>'ticket')::uuid;if not found then return null;end if;
 select * into z from nimena_v3_config.test_certificate_drafts where id=k.draft_id;
 select * into c from nimena_v3_config.intake_cases where id=z.case_id for update;
 select * into z from nimena_v3_config.test_certificate_drafts where id=k.draft_id for update;
 select * into k from nimena_v3_config.test_certificate_tickets where id=k.id for update;
 office_name:=case k.operation when 'render' then 'secretariat' else 'national_chair' end;
 if k.consumed_at is not null or k.expires_at<=now() or z.state<>'awaiting_render' or not nimena_v3_config.test_certificate_current(z.id) or not nimena_v3_config.test_certificate_actor(c.id,k.actor_id,office_name) then return null;end if;
 select * into a from nimena_v3_config.test_certificate_artifacts where draft_id=z.id for update;
 if k.operation='render' then
 if a.draft_id is not null or length(coalesce(p->>'pdf_base64','')) not between 100 and 1000000 then return null;end if;
 raw:=decode(p->>'pdf_base64','base64');
 if substring(raw from 1 for 5)<>convert_to('%PDF-','UTF8') or encode(sha256(raw),'hex') is distinct from p->>'digest' then return null;end if;
 insert into nimena_v3_config.test_certificate_artifacts(draft_id,pdf_base64,sha256,rendered_by) values(z.id,p->>'pdf_base64',p->>'digest',k.actor_id);
 insert into nimena_v3_config.test_certificate_events(draft_id,actor_id,action,reason) values(z.id,k.actor_id,'rendered_test',k.reason);
 else
 if a.draft_id is null or a.manifest is not null or a.rendered_by=k.actor_id or z.prepared_by=k.actor_id or a.sha256 is distinct from k.digest then return null;end if;
 if length(coalesce(p->>'manifest','')) not between 20 and 4000 or coalesce(p->>'signature','')!~'^[A-Za-z0-9+/]{86}==$' or coalesce(p->>'key_id','')!~'^[a-f0-9]{64}$' then return null;end if;
 m:=(p->>'manifest')::jsonb;
 if m->>'scope' is distinct from 'NIMENA_V3_TEST_SPECIMEN' or m->>'draft_id' is distinct from z.id::text or m->>'case_id' is distinct from c.id::text
 or m->>'revision' is distinct from z.case_revision::text or m->>'version' is distinct from z.version::text or m->>'sha256' is distinct from a.sha256
 or m->>'signer_id' is distinct from k.actor_id::text or m->>'key_id' is distinct from p->>'key_id' or (m->>'endorsed_at')::timestamptz is distinct from k.created_at then return null;end if;
 update nimena_v3_config.test_certificate_artifacts set manifest=p->>'manifest',signature_base64=p->>'signature',key_id=p->>'key_id',signer_id=k.actor_id,endorsed_at=k.created_at where draft_id=z.id;
 update nimena_v3_config.test_certificate_drafts set state='endorsed_test' where id=z.id;
 insert into nimena_v3_config.test_certificate_events(draft_id,actor_id,action,reason) values(z.id,k.actor_id,'endorsed_test',k.reason);
 perform nimena_v3_config.add_lifecycle_notice(c.owner_id,c.id,c.revision,'certificate_test_endorsed',z.id::text);
 end if;
 update nimena_v3_config.test_certificate_tickets set consumed_at=now() where id=k.id;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(k.actor_id,'certificate_test_'||k.operation,z.id);
 return jsonb_build_object('id',z.id);
end$$;
create function public.v3_certificate_artifact_finish(p jsonb) returns jsonb language sql security invoker set search_path='' as $$select nimena_v3_config.certificate_artifact_finish(p)$$;
revoke all on function nimena_v3_config.test_certificate_register(uuid),nimena_v3_config.test_certificate_current(uuid),nimena_v3_config.test_certificate_actor(uuid,uuid,text),nimena_v3_config.certificate_artifact_dispatch(text,jsonb),nimena_v3_config.certificate_artifact_finish(jsonb),public.v3_certificate_artifact_finish(jsonb) from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.certificate_artifact_finish(jsonb),public.v3_certificate_artifact_finish(jsonb) to service_role;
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
 return nimena_v3_config.certificate_artifact_dispatch(op,p);
end$function$;
commit;
