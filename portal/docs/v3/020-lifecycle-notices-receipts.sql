-- Staged: lifecycle inbox and sandbox receipts. No live billing or external delivery enabled.
begin;
create table nimena_v3_config.lifecycle_notices(
 id uuid primary key default gen_random_uuid(),recipient_id uuid not null references auth.users(id),
 case_id uuid not null references nimena_v3_config.intake_cases(id),case_revision integer not null,
 kind text not null,source_key text not null,created_at timestamptz not null default now(),read_at timestamptz,
 email_state text not null default 'queued' check(email_state in ('queued','sending','provider_accepted','delivery_unknown')),
 provider_id text,claimed_at timestamptz,unique(recipient_id,source_key,kind));
create index v3_notice_recipient on nimena_v3_config.lifecycle_notices(recipient_id,created_at desc);
alter table nimena_v3_config.lifecycle_notices enable row level security;
revoke all on nimena_v3_config.lifecycle_notices from public,anon,authenticated,service_role;
create function nimena_v3_config.add_lifecycle_notice(p_recipient uuid,p_case uuid,p_revision integer,p_kind text,p_key text)
returns void language sql set search_path='' as $$
insert into nimena_v3_config.lifecycle_notices(recipient_id,case_id,case_revision,kind,source_key)
select p_recipient,p_case,p_revision,p_kind,p_key
where exists(select 1 from nimena_v3_config.actors a join auth.users u on u.id=a.user_id where a.user_id=p_recipient and a.enabled and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now()))
on conflict(recipient_id,source_key,kind) do nothing;
$$;
create function nimena_v3_config.capture_lifecycle_notice() returns trigger language plpgsql set search_path='' as $$
declare cid uuid; rev integer; owner_id uuid; kind text; source text; j jsonb:=to_jsonb(new); previous jsonb; recipient uuid; stage text; office_name text;
begin
 if tg_op='UPDATE' then previous:=to_jsonb(old);end if;
 if tg_table_name='intake_cases' then
  if j->>'state'<>'test_ready' or (tg_op='UPDATE' and previous->>'state'='test_ready' and previous->>'revision'=j->>'revision') then return new;end if;
  cid:=(j->>'id')::uuid;rev:=(j->>'revision')::int;kind:='application_received';source:=cid::text||':'||rev;
 elsif tg_table_name='correction_requests' then
  if j->>'state'<>'requested' or tg_op<>'INSERT' then return new;end if;
  cid:=(j->>'case_id')::uuid;rev:=(j->>'requested_revision')::int;kind:='correction_requested';source:=j->>'id';
 elsif tg_table_name='professional_endorsements' then
  cid:=(j->>'case_id')::uuid;rev:=(j->>'case_revision')::int;
  if tg_op='INSERT' then kind:='sponsor_request';recipient:=(j->>'sponsor_id')::uuid;
  elsif j->>'state' is distinct from previous->>'state' and j->>'state' in ('endorsed','declined','withdrawn','clarification_required') then kind:='sponsor_'||(j->>'state');
  else return new;end if;
  source:=(j->>'id')||':'||coalesce(j->>'responded_at','initial');
 elsif tg_table_name='benefactor_requests' then
  if tg_op<>'UPDATE' or j->>'state' is not distinct from previous->>'state' or j->>'state' not in ('confirmed','declined','revoked') then return new;end if;
  cid:=(j->>'case_id')::uuid;rev:=(j->>'case_revision')::int;kind:='benefactor_'||(j->>'state');source:=j->>'id';
 elsif tg_table_name='institutional_events' then
  cid:=(j->>'case_id')::uuid;rev:=(j->>'case_revision')::int;kind:='stage_'||(j->>'to_stage');source:=j->>'id';
 elsif tg_table_name='payment_test_attempts' then
  if tg_op<>'UPDATE' or j->>'state' is not distinct from previous->>'state' or j->>'state' not in ('verified','reversed') then return new;end if;
  cid:=(j->>'case_id')::uuid;rev:=(j->>'case_revision')::int;kind:='payment_'||(j->>'state');source:=j->>'reference';
 elsif tg_table_name='institutional_assignments' then
  if j->>'enabled'<>'true' or (tg_op='UPDATE' and previous->>'enabled'='true') then return new;end if;
  cid:=(j->>'case_id')::uuid;recipient:=(j->>'user_id')::uuid;kind:='office_assigned';source:=cid::text||':'||(j->>'user_id')||':'||(j->>'office')||':'||gen_random_uuid()::text;
 elsif tg_table_name='test_certificate_drafts' then
  if tg_op<>'INSERT' then return new;end if;
  cid:=(j->>'case_id')::uuid;rev:=(j->>'case_revision')::int;kind:='certificate_review_requested';source:=j->>'id';
  for recipient in select a.user_id from nimena_v3_config.institutional_assignments a where a.case_id=cid and a.office='national_chair' and nimena_v3_config.institutional_can(cid,a.user_id,a.office) loop
   perform nimena_v3_config.add_lifecycle_notice(recipient,cid,rev,kind,source);
  end loop;return new;
 else return new;end if;
 select c.owner_id,coalesce(rev,c.revision) into owner_id,rev from nimena_v3_config.intake_cases c where c.id=cid;
 if not found then return new;end if;
 perform nimena_v3_config.add_lifecycle_notice(coalesce(recipient,owner_id),cid,rev,kind,source);
 if tg_table_name='institutional_events' then
  stage:=j->>'to_stage';
  select case stage when 'review' then f.review_body when 'chair' then f.review_body||'_chair' when 'national' then 'national_chair' when 'council' then 'council' when 'final_list' then 'council_chair' when 'conditions' then 'finance' else null end
  into office_name from nimena_v3_config.intake_cases c join nimena_v3_config.form_profiles f on f.grade=c.grade and f.rule_version=c.rule_version where c.id=cid;
  for recipient in select a.user_id from nimena_v3_config.institutional_assignments a where a.case_id=cid and a.office=office_name and nimena_v3_config.institutional_can(cid,a.user_id,a.office) loop
   perform nimena_v3_config.add_lifecycle_notice(recipient,cid,rev,'office_action_required',source);
  end loop;
 end if;
 return new;
end$$;
create trigger v3_notice_intake after insert or update of state,revision on nimena_v3_config.intake_cases for each row execute function nimena_v3_config.capture_lifecycle_notice();
create trigger v3_notice_correction after insert on nimena_v3_config.correction_requests for each row execute function nimena_v3_config.capture_lifecycle_notice();
create trigger v3_notice_sponsor after insert or update of state on nimena_v3_config.professional_endorsements for each row execute function nimena_v3_config.capture_lifecycle_notice();
create trigger v3_notice_benefactor after update of state on nimena_v3_config.benefactor_requests for each row execute function nimena_v3_config.capture_lifecycle_notice();
create trigger v3_notice_stage after insert on nimena_v3_config.institutional_events for each row execute function nimena_v3_config.capture_lifecycle_notice();
create trigger v3_notice_payment after update of state on nimena_v3_config.payment_test_attempts for each row execute function nimena_v3_config.capture_lifecycle_notice();
create trigger v3_notice_assignment after insert or update of enabled on nimena_v3_config.institutional_assignments for each row execute function nimena_v3_config.capture_lifecycle_notice();
create trigger v3_notice_certificate after insert on nimena_v3_config.test_certificate_drafts for each row execute function nimena_v3_config.capture_lifecycle_notice();
create function nimena_v3_config.lifecycle_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
 join nimena_v3_config.monetary_catalogue t on t.rule_version=c.rule_version and t.charge_code=a.charge_code and t.basis=c.grade
 where a.reference=p->>'reference' and a.payer_id=u and c.owner_id=u and a.state='verified' and a.paid_at is not null and a.provider_id is not null and a.currency='NGN' and a.amount_minor=t.amount_minor;
 return r;
end$$;
-- Service-only claim; allowlist is mandatory. No sensitive case information is sent in email.
create function nimena_v3_config.lifecycle_mail_claim(p_allow text[]) returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
 if coalesce(cardinality(p_allow),0)=0 then return '[]';end if;
 -- Ambiguous sends are not automatically retried.
 update nimena_v3_config.lifecycle_notices set email_state='delivery_unknown' where email_state='sending' and claimed_at<now()-interval '5 minutes';
 with eligible as (
 select n.id,lower(u.email) as email from nimena_v3_config.lifecycle_notices n join auth.users u on u.id=n.recipient_id
 join nimena_v3_config.actors a on a.user_id=u.id and a.enabled
 where n.email_state='queued' and n.created_at>now()-interval '24 hours' and lower(u.email)=any(p_allow)
 and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now())
 order by n.created_at,n.id limit 10 for update of n skip locked),
 claimed as (update nimena_v3_config.lifecycle_notices n set email_state='sending',claimed_at=now() from eligible e where n.id=e.id returning n.id,n.kind,e.email)
 select coalesce(jsonb_agg(to_jsonb(claimed)),'[]') into result from claimed;
 return result;
end$$;
create function nimena_v3_config.lifecycle_mail_finish(p_id uuid,p_provider text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 update nimena_v3_config.lifecycle_notices set email_state=case when nullif(btrim(p_provider),'') is null then 'delivery_unknown' else 'provider_accepted' end,provider_id=nullif(left(p_provider,200),'') where id=p_id and email_state='sending';
 return found;
end$$;
create function public.v3_lifecycle_mail_claim(p_allow text[]) returns jsonb language sql security invoker set search_path='' as $$select nimena_v3_config.lifecycle_mail_claim(p_allow)$$;
create function public.v3_lifecycle_mail_finish(p_id uuid,p_provider text) returns boolean language sql security invoker set search_path='' as $$select nimena_v3_config.lifecycle_mail_finish(p_id,p_provider)$$;
revoke all on function nimena_v3_config.add_lifecycle_notice(uuid,uuid,integer,text,text),nimena_v3_config.capture_lifecycle_notice(),nimena_v3_config.lifecycle_dispatch(text,jsonb),nimena_v3_config.lifecycle_mail_claim(text[]),nimena_v3_config.lifecycle_mail_finish(uuid,text),public.v3_lifecycle_mail_claim(text[]),public.v3_lifecycle_mail_finish(uuid,text) from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.lifecycle_mail_claim(text[]),nimena_v3_config.lifecycle_mail_finish(uuid,text),public.v3_lifecycle_mail_claim(text[]),public.v3_lifecycle_mail_finish(uuid,text) to service_role;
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
 return nimena_v3_config.lifecycle_dispatch(op,p);
end$function$;
commit;
