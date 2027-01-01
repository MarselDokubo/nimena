-- Historical copy of live migration 20261216120504; do not reapply to that database.
alter table nimena_v3_config.benefactor_requests add column accepted_kobo bigint check(accepted_kobo is null or accepted_kobo between 0 and limit_kobo), add column response_method text check(response_method is null or response_method='email_code'), add column applicant_notice_state text check(applicant_notice_state is null or applicant_notice_state in ('pending','provider_accepted','delivery_unknown'));
create table nimena_v3_config.external_benefactor_invites(
 request_id uuid primary key references nimena_v3_config.benefactor_requests(id),
 token_hash text not null unique check(token_hash ~ '^[0-9a-f]{64}$'),
 issued_at timestamptz not null default now(),
 otp_hash text, otp_expires_at timestamptz, otp_sent_at timestamptz,
 otp_sends int not null default 0 check(otp_sends between 0 and 3),
 otp_attempts int not null default 0 check(otp_attempts between 0 and 5),
 consumed_at timestamptz, relationship text, comments text,
 decision text check(decision is null or decision in ('full','partial','decline'))
);
alter table nimena_v3_config.external_benefactor_invites enable row level security;
revoke all on nimena_v3_config.external_benefactor_invites from public,anon,authenticated,service_role;
create function nimena_v3_config.guest_benefactor(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $fn$
declare r nimena_v3_config.benefactor_requests%rowtype; c nimena_v3_config.intake_cases%rowtype; e nimena_v3_config.external_benefactor_invites%rowtype; rid uuid; cid uuid; decision text; amount bigint; applicant_email text; hash text; ok jsonb:=jsonb_build_object('state','ok');
begin
 if op='issue' or op='notice' then
  rid:=(p->>'id')::uuid;
 else
  hash:=p->>'token_hash';
  if hash is null or hash !~ '^[0-9a-f]{64}$' then return jsonb_build_object('state','invalid');end if;
  select request_id into rid from nimena_v3_config.external_benefactor_invites where token_hash=hash;
 end if;
 select case_id into cid from nimena_v3_config.benefactor_requests where id=rid;
 if not found then return jsonb_build_object('state','invalid');end if;
 select * into c from nimena_v3_config.intake_cases where id=cid for update;
 select * into r from nimena_v3_config.benefactor_requests where id=rid for update;
 if op='notice' then
  if r.response_method='email_code' and r.applicant_notice_state='pending' then
   update nimena_v3_config.benefactor_requests set applicant_notice_state=case when p->>'accepted'='yes' then 'provider_accepted' else 'delivery_unknown' end where id=rid;
   return ok;
  end if;
  return jsonb_build_object('state','invalid');
 end if;
 if r.state<>'pending' or r.expires_at<=now() or r.case_revision<>c.revision or c.state<>'test_ready' then return jsonb_build_object('state','invalid');end if;
 if op='issue' then
  if c.owner_id is distinct from (p->>'owner_id')::uuid or not exists(select 1 from nimena_v3_config.actors a where a.user_id=c.owner_id and a.role='applicant' and a.enabled) or not coalesce((p->'allow') ? r.payer_email,false) then return jsonb_build_object('state','invalid');end if;
  hash:=p->>'token_hash';
  if hash is null or hash !~ '^[0-9a-f]{64}$' then return jsonb_build_object('state','invalid');end if;
  if exists(select 1 from nimena_v3_config.external_benefactor_invites where request_id=rid) then return jsonb_build_object('state','not_queued');end if;
  if (select count(*) from nimena_v3_config.external_benefactor_invites x join nimena_v3_config.benefactor_requests b on b.id=x.request_id where b.case_id=cid and x.issued_at>now()-interval '1 day')>=3 then return jsonb_build_object('state','rate_limited');end if;
  update nimena_v3_config.invitation_delivery set state='sending',provider_id=null,updated_at=now() where request_id=rid and state in ('queued','provider_accepted');
  if not found then return jsonb_build_object('state','not_queued');end if;
  insert into nimena_v3_config.external_benefactor_invites(request_id,token_hash) values(rid,hash);
  return ok||jsonb_build_object('payer_email',r.payer_email,'purpose',r.purpose,'limit_kobo',r.limit_kobo,'grade',c.grade,'applicant',coalesce(nullif(c.payload->>'name',''),'NIMENA applicant'),'reference',c.id,'expires_at',r.expires_at);
 end if;
 select * into e from nimena_v3_config.external_benefactor_invites where request_id=rid and token_hash=hash for update;
 if not found or e.consumed_at is not null then return jsonb_build_object('state','invalid');end if;
 if op='view' then return ok||jsonb_build_object('purpose',r.purpose,'limit_kobo',r.limit_kobo,'grade',c.grade,'expires_at',r.expires_at);end if;
 if op='otp' then
  if e.otp_sends>=3 or (e.otp_sent_at is not null and e.otp_sent_at>now()-interval '60 seconds') then return jsonb_build_object('state','rate_limited');end if;
  if coalesce(p->>'otp_hash','') !~ '^[0-9a-f]{64}$' then return jsonb_build_object('state','invalid');end if;
  update nimena_v3_config.external_benefactor_invites set otp_hash=p->>'otp_hash',otp_expires_at=least(now()+interval '10 minutes',r.expires_at),otp_sent_at=now(),otp_sends=otp_sends+1,otp_attempts=0 where request_id=rid;
  return ok||jsonb_build_object('payer_email',r.payer_email,'request_id',rid,'send_number',e.otp_sends+1);
 end if;
 if op<>'respond' then return jsonb_build_object('state','invalid');end if;
 if e.otp_hash is null or e.otp_expires_at<=now() or e.otp_attempts>=5 then return jsonb_build_object('state','code_expired');end if;
 if e.otp_hash is distinct from p->>'otp_hash' then
  update nimena_v3_config.external_benefactor_invites set otp_attempts=otp_attempts+1 where request_id=rid;
  return jsonb_build_object('state','wrong_code');
 end if;
 decision:=p->>'decision';
 if decision is null or decision not in ('full','partial','decline') or p->>'consent' is distinct from 'yes' or coalesce(p->>'relationship','') not in ('Parent / guardian','Relative','Friend','Mentor','Employer','Educational institution','Foundation','Professional organisation','Other') or length(coalesce(p->>'comments',''))>1000 then return jsonb_build_object('state','invalid_response');end if;
 if decision='full' then amount:=r.limit_kobo;elsif decision='decline' then amount:=0;else
  if coalesce(p->>'amount_kobo','') !~ '^[0-9]{1,11}$' then return jsonb_build_object('state','invalid_response');end if;
  amount:=(p->>'amount_kobo')::bigint;
  if amount<=0 or amount>=r.limit_kobo then return jsonb_build_object('state','invalid_response');end if;
 end if;
 update nimena_v3_config.benefactor_requests set state=case when decision='decline' then 'declined' else 'confirmed' end, accepted_kobo=amount,response_method='email_code',responded_at=now(),applicant_notice_state='pending' where id=rid;
 update nimena_v3_config.external_benefactor_invites set consumed_at=now(),otp_hash=null,otp_expires_at=null,relationship=p->>'relationship',comments=nullif(p->>'comments',''),decision=decision where request_id=rid;
 select email into applicant_email from auth.users where id=c.owner_id and email_confirmed_at is not null;
 return ok||jsonb_build_object('decision',decision,'amount_kobo',amount,'request_id',rid,'applicant_email',applicant_email,'case_id',c.id,'purpose',r.purpose);
end $fn$;
create function public.v3_guest_benefactor(op text,p jsonb) returns jsonb language sql security invoker set search_path='' as $$select nimena_v3_config.guest_benefactor(op,p)$$;
revoke all on function nimena_v3_config.guest_benefactor(text,jsonb),public.v3_guest_benefactor(text,jsonb) from public,anon,authenticated;
grant execute on function nimena_v3_config.guest_benefactor(text,jsonb),public.v3_guest_benefactor(text,jsonb) to service_role;
