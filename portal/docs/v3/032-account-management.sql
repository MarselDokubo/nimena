-- 032: account management, invitation delivery and applicant-only enrollment.
begin;
alter table nimena_v3_config.account_invitations add column delivery_state text not null default 'not_sent' check(delivery_state in ('not_sent','sending','provider_accepted','delivery_unknown')),add column provider_id text,add column sent_at timestamptz;
create or replace function nimena_v3_config.invitation_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();e text;r text;o text;h text;why text;v uuid;existing_role text;i nimena_v3_config.account_invitations%rowtype;before_row jsonb;flag boolean;
begin
 if op in ('notice_summary','notice_read_all') then
 if not exists(select 1 from nimena_v3_config.actors a join auth.users x on x.id=a.user_id where a.user_id=u and a.enabled and x.email_confirmed_at is not null and not coalesce(x.is_anonymous,false) and (x.banned_until is null or x.banned_until<now()) and (a.role in ('applicant','nominator','benefactor') or auth.jwt()->>'aal'='aal2')) then raise exception 'Verified session required';end if;
 if op='notice_read_all' then update nimena_v3_config.lifecycle_notices set read_at=now() where recipient_id=u and read_at is null;end if;
 return jsonb_build_object('unread',(select count(*) from nimena_v3_config.lifecycle_notices where recipient_id=u and read_at is null));
 end if;
 if op not in ('account_invite_list','account_invite_create','account_invite_revoke','account_test_disable','account_list','account_status','account_role_change','account_invite_resend','account_invite_mail_claim') then return nimena_v3_config.certificate_artifact_dispatch(op,p);end if;
 if not nimena_v3_config.admin_access(u,'admin') or auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'Current test administrator with MFA required';end if;
 if op in ('account_invite_create','account_invite_resend') then perform pg_advisory_xact_lock(hashtextextended('v3-invitation-admin:'||u::text,0));end if;
 if op='account_invite_list' then return coalesce((select jsonb_agg(to_jsonb(x)-'token_hash' order by x.created_at desc) from (select * from nimena_v3_config.account_invitations order by created_at desc limit 100) x),'[]');end if;
 if op='account_list' then
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.email) from (select a.user_id,z.email,a.role,a.enabled,z.email_confirmed_at is not null as verified,
 (select string_agg(o.office,', ' order by o.office) from nimena_v3_config.test_appointment_directory o where o.user_id=a.user_id and o.revoked_at is null and (o.ends_at is null or o.ends_at>now())) as offices,
 exists(select 1 from nimena_v3_config.dual_test_identities d where d.user_id=a.user_id) as legacy_linked,
 (a.role<>'admin' and a.user_id<>u and not exists(select 1 from nimena_v3_config.dual_test_identities d where d.user_id=a.user_id)) as manageable
 from nimena_v3_config.actors a join auth.users z on z.id=a.user_id where strpos(lower(concat_ws(' ',z.email,a.role)),lower(left(coalesce(p->>'search',''),150)))>0 order by z.email limit 50 offset least(1000,greatest(0,coalesce((p->>'page')::int,0)))*50) x),'[]');
 end if;
 if op='account_invite_mail_claim' then
 select * into i from nimena_v3_config.account_invitations where id=(p->>'id')::uuid for update;
 if not found or i.issued_by<>u or i.token_hash is distinct from p->>'token_hash' or i.revoked_at is not null or i.consumed_at is not null or i.expires_at<=now() or i.delivery_state<>'not_sent' then return null;end if;
 update nimena_v3_config.account_invitations set delivery_state='sending' where id=i.id;
 return jsonb_build_object('id',i.id,'email',i.email,'role',i.role,'office',i.office,'expires_at',i.expires_at);
 end if;
 if op='account_role_change' then
 v:=(p->>'user_id')::uuid;r:=p->>'role';o:=nullif(p->>'office','');why:=btrim(coalesce(p->>'authority',''));
 if v=u or length(why) not between 3 and 2000 or not coalesce(((r in ('applicant','benefactor') and o is null) or (r='reviewer' and o in ('committee','board')) or (r='officer' and o in ('secretariat','committee_chair','board_chair','national_chair','council','council_chair','finance')) or (r='auditor' and o='auditor')),false)
 or exists(select 1 from nimena_v3_config.dual_test_identities where user_id=v) then raise exception 'Independent role review required';end if;
 select to_jsonb(a) into before_row from nimena_v3_config.actors a where a.user_id=v and a.role in ('applicant','benefactor','reviewer','officer','auditor') and a.enabled for update;
 if before_row is null or exists(select 1 from nimena_v3_config.intake_cases where owner_id=v) or exists(select 1 from nimena_v3_config.institutional_assignments where user_id=v)
 or exists(select 1 from nimena_v3_config.reviewer_assignments where reviewer_id=v) or exists(select 1 from nimena_v3_config.professional_endorsements where sponsor_id=v)
 or exists(select 1 from nimena_v3_config.honorary_endorsements where nominator_id=v) or exists(select 1 from nimena_v3_config.benefactor_requests b join auth.users z on lower(z.email)=b.payer_email where z.id=v)
 or exists(select 1 from nimena_v3_config.test_register where user_id=v) then raise exception 'Existing workflow history requires independent review';end if;
 update nimena_v3_config.controlled_test_offices set revoked_at=coalesce(revoked_at,now()) where user_id=v;
 update nimena_v3_config.reviewer_offices set enabled=false where user_id=v;
 update nimena_v3_config.actors set role=r where user_id=v;
 if o is not null then insert into nimena_v3_config.controlled_test_offices(user_id,office,authority,ends_at) values(v,o,'Controlled V3 test only: '||why,now()+interval '90 days') on conflict(user_id,office) do update set revoked_at=null,starts_at=now(),ends_at=excluded.ends_at,authority=excluded.authority;end if;
 if r='reviewer' then insert into nimena_v3_config.reviewer_offices(user_id,body,enabled) values(v,o,true) on conflict(user_id) do update set body=excluded.body,enabled=true;end if;
 insert into nimena_v3_config.admin_events(actor_id,action,object_id,reason,authority,before_record,after_record) values(u,op,v,why,'Controlled account role change',before_row,before_row||jsonb_build_object('role',r,'office',o));
 elsif op='account_status' then
 v:=(p->>'user_id')::uuid;why:=btrim(coalesce(p->>'authority',''));flag:=(p->>'enabled')::boolean;
 if v=u or flag is null or length(why) not between 3 and 2000 or exists(select 1 from nimena_v3_config.dual_test_identities where user_id=v) then raise exception 'Independent account review required';end if;
 select to_jsonb(a) into before_row from nimena_v3_config.actors a where user_id=v and role<>'admin' for update;
 if before_row is null then raise exception 'Account unavailable';end if;
 if flag and before_row->>'role' in ('officer','reviewer','auditor') and not exists(select 1 from nimena_v3_config.controlled_test_offices where user_id=v and revoked_at is null and ends_at>now()) then raise exception 'Current appointment required';end if;
 update nimena_v3_config.actors set enabled=flag where user_id=v;
 insert into nimena_v3_config.admin_events(actor_id,action,object_id,reason,authority,before_record,after_record) values(u,op,v,why,'Controlled account access',before_row,before_row||jsonb_build_object('enabled',flag));
 elsif op='account_invite_resend' then
 select * into i from nimena_v3_config.account_invitations where id=(p->>'id')::uuid and consumed_at is null and revoked_at is null for update;
 if not found then return jsonb_build_object('error','unavailable');end if;
 perform pg_advisory_xact_lock(hashtextextended(i.email,0));
 if exists(select 1 from auth.users z where lower(z.email)=i.email) then return jsonb_build_object('error','existing_account');end if;
 if (select count(*) from nimena_v3_config.account_invitations where issued_by=u and created_at>now()-interval '1 hour')>=30 or i.created_at>now()-interval '60 seconds' or (select count(*) from nimena_v3_config.account_invitations where email=i.email and created_at>now()-interval '1 day')>=5 then return jsonb_build_object('error','rate_limit');end if;
 h:=p->>'token_hash';if coalesce(h,'')!~'^[a-f0-9]{64}$' then raise exception 'Invalid token';end if;
 update nimena_v3_config.account_invitations set revoked_at=now() where id=i.id;
 insert into nimena_v3_config.account_invitations(email,role,office,token_hash,issued_by,authority) values(i.email,i.role,i.office,h,u,i.authority) returning id into v;
 elsif op='account_test_disable' then
 why:=btrim(coalesce(p->>'authority',''));
 if length(why) not between 3 and 2000 then raise exception 'Revocation reason required';end if;
 select consumed_by into v from nimena_v3_config.account_invitations where id=(p->>'id')::uuid and consumed_by is not null for update;
 if v is null or v=u then raise exception 'Invited account unavailable';end if;
 update nimena_v3_config.actors set enabled=false where user_id=v and role<>'admin';
 if not found then raise exception 'Invited account unavailable';end if;
 update nimena_v3_config.controlled_test_offices set revoked_at=coalesce(revoked_at,now()) where user_id=v;
 update nimena_v3_config.reviewer_offices set enabled=false where user_id=v;
 insert into nimena_v3_config.admin_events(actor_id,action,object_id,reason,authority) values(u,op,v,why,'Controlled test account revocation');
 elsif op='account_invite_revoke' then
 update nimena_v3_config.account_invitations set revoked_at=now() where id=(p->>'id')::uuid and consumed_at is null and revoked_at is null returning id into v;
 if v is null then raise exception 'Invitation unavailable';end if;
 else
 e:=lower(btrim(coalesce(p->>'email','')));r:=p->>'role';o:=nullif(p->>'office','');h:=p->>'token_hash';why:=btrim(coalesce(p->>'authority',''));
 if r in ('applicant','benefactor') then why:='Account access authorised by administrator';end if;
 if e!~'^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' or length(e)>254 or length(why) not between 3 and 2000 or coalesce(h,'')!~'^[a-f0-9]{64}$' or coalesce(r,'') not in ('applicant','benefactor','reviewer','officer','auditor') then raise exception 'Invalid test invitation';end if;
 perform pg_advisory_xact_lock(hashtextextended(e,0));
 if exists(select 1 from auth.users x where lower(x.email)=e) then
 select a.role,(select q.office from nimena_v3_config.test_appointment_directory q where q.user_id=x.id and q.revoked_at is null and (q.ends_at is null or q.ends_at>now()) order by q.starts_at desc limit 1) into existing_role,o from auth.users x left join nimena_v3_config.actors a on a.user_id=x.id where lower(x.email)=e;
 return jsonb_build_object('error','existing_account','role',coalesce(existing_role,'existing account'),'office',o);
 end if;
 if (select count(*) from nimena_v3_config.account_invitations where issued_by=u and created_at>now()-interval '1 hour')>=30 or (select count(*) from nimena_v3_config.account_invitations where email=e and created_at>now()-interval '1 day')>=5 then return jsonb_build_object('error','rate_limit');end if;
 update nimena_v3_config.account_invitations set revoked_at=now() where email=e and consumed_at is null and revoked_at is null;
 insert into nimena_v3_config.account_invitations(email,role,office,token_hash,issued_by,authority) values(e,r,o,h,u,why) returning id into v;
 end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,v);
 return jsonb_build_object('id',v);
end$$;

create or replace function nimena_v3_config.enroll_confirmed_signup(p_privacy_version text) returns boolean
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from nimena_v3_config.registration_policy p where singleton and enabled and privacy_version=p_privacy_version) then return false;end if;
 -- Lock identity to serialize duplicate enrolments.
 perform 1 from auth.users x where x.id=u and x.email_confirmed_at is not null and not coalesce(x.is_anonymous,false)
 and (x.banned_until is null or x.banned_until<now()) and x.created_at>now()-interval '24 hours' and x.raw_user_meta_data @> '{"nimena_v3_signup":true}'::jsonb for update;
 if not found then return false;end if;
 if exists(select 1 from public.user_roles r where r.user_id=u and r.revoked_at is null and r.role<>'applicant')
 or exists(select 1 from nimena_v2.test_access t where t.user_id=u)
 or exists(select 1 from nimena_v2.appointments a where a.user_id=u)
 or exists(select 1 from nimena_v3_config.dual_test_identities d where d.user_id=u)
 or exists(select 1 from public.application_drafts d where d.user_id=u)
 or exists(select 1 from public.membership_applications a where a.applicant_id=u)
 or exists(select 1 from public.test_membership_records r where r.user_id=u)
 or exists(select 1 from nimena_v2.register r where r.user_id=u)
 or exists(select 1 from nimena_v3_config.initial_admin_invitation i join auth.users z on lower(z.email)=i.email where z.id=u and i.revoked_at is null and i.consumed_at is null and i.expires_at>now())
 or exists(select 1 from nimena_v3_config.account_invitations i join auth.users z on lower(z.email)=i.email where z.id=u and i.revoked_at is null and i.consumed_at is null and i.expires_at>now()) then return false;end if;
 if exists(select 1 from nimena_v3_config.actors a where a.user_id=u) then
 return exists(select 1 from nimena_v3_config.actors a join nimena_v3_config.registration_consents c on c.user_id=a.user_id where a.user_id=u and a.role='applicant' and a.enabled and c.privacy_version=p_privacy_version);end if;
 update public.user_roles set revoked_at=now() where user_id=u and role='applicant' and revoked_at is null;
 insert into nimena_v3_config.actors(user_id,role,enabled) values(u,'applicant',true);
 insert into nimena_v3_config.registration_consents(user_id,privacy_version) values(u,p_privacy_version);
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'confirmed_public_test_registration',u);
 return true;
end$$;

create function nimena_v3_config.account_invite_mail_finish(p_id uuid,p_provider text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 update nimena_v3_config.account_invitations set delivery_state=case when p_provider is null then 'delivery_unknown' else 'provider_accepted' end,provider_id=p_provider,sent_at=now() where id=p_id and delivery_state='sending';
 return found;
end$$;
create function public.v3_account_invite_mail_finish(p_id uuid,p_provider text) returns boolean language sql security invoker set search_path='' as $$select nimena_v3_config.account_invite_mail_finish(p_id,p_provider)$$;
revoke all on function nimena_v3_config.account_invite_mail_finish(uuid,text),public.v3_account_invite_mail_finish(uuid,text) from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.account_invite_mail_finish(uuid,text),public.v3_account_invite_mail_finish(uuid,text) to service_role;
grant execute on function nimena_v3_config.enroll_confirmed_signup(text),public.v3_enroll_confirmed_signup(text) to authenticated;
insert into nimena_v3_config.registration_policy(singleton,enabled,privacy_version,authority) values(true,true,'test-2026-12-10','Applicant-only self-registration authorised for controlled evaluation on 2026-12-17') on conflict(singleton) do update set enabled=true,privacy_version=excluded.privacy_version,authority=excluded.authority;
commit;