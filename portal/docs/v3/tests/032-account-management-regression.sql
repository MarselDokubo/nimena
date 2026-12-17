-- Fictional accounts and invites, no mail delivery; rollback required.
begin;
do $test$ declare u uuid;invite_id uuid;r jsonb;blocked boolean:=false;fresh uuid:=gen_random_uuid();begin
 if nimena_v3_config.enroll_confirmed_signup('test-2026-12-10') or has_function_privilege('authenticated','public.v3_account_invite_mail_finish(uuid,text)','execute') then raise exception 'Unauthorised enrollment or delivery';end if;
 select a.user_id into strict u from nimena_v3_config.actors a where a.role='admin' and a.enabled;
 perform set_config('request.jwt.claim.sub',u::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','aal','aal1')::text,true);
 begin perform public.v3_isolated_workspace('account_list','{}');exception when others then blocked:=true;end;
 if not blocked then raise exception 'MFA gate missing';end if;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','aal','aal2')::text,true);
 r:=public.v3_isolated_workspace('account_list','{}');if jsonb_typeof(r)<>'array' or jsonb_array_length(r)=0 then raise exception 'Account list missing';end if;
 r:=public.v3_isolated_workspace('account_invite_create',jsonb_build_object('email','connectmarsel@gmail.com','role','benefactor','office','','token_hash',repeat('a',64)));
 if r->>'error' is distinct from 'existing_account' or r->>'role' is distinct from 'benefactor' then raise exception 'Existing account detection failed';end if;
 r:=public.v3_isolated_workspace('account_invite_create',jsonb_build_object('email','fixture-invite@example.invalid','role','benefactor','office','','token_hash',repeat('b',64)));
 invite_id:=(r->>'id')::uuid;if invite_id is null then raise exception 'Invitation creation failed';end if;
 if public.v3_isolated_workspace('account_invite_mail_claim',jsonb_build_object('id',invite_id,'token_hash',repeat('c',64))) is not null then raise exception 'Wrong token accepted';end if;
 r:=public.v3_isolated_workspace('account_invite_mail_claim',jsonb_build_object('id',invite_id,'token_hash',repeat('b',64)));
 if r->>'email' is distinct from 'fixture-invite@example.invalid' then raise exception 'Recipient binding failed';end if;
 if public.v3_isolated_workspace('account_invite_mail_claim',jsonb_build_object('id',invite_id,'token_hash',repeat('b',64))) is not null then raise exception 'Duplicate send';end if;
 if not nimena_v3_config.account_invite_mail_finish(invite_id,'fixture-provider') then raise exception 'Delivery update failed';end if;
 update nimena_v3_config.account_invitations set created_at=now()-interval '2 minutes' where account_invitations.id=invite_id;
 r:=public.v3_isolated_workspace('account_invite_resend',jsonb_build_object('id',invite_id,'token_hash',repeat('d',64)));
 if r->>'id' is null or nimena_v3_config.invite_check(repeat('b',64),'fixture-invite@example.invalid') or not nimena_v3_config.invite_check(repeat('d',64),'fixture-invite@example.invalid') then raise exception 'Resend did not rotate';end if;
 r:=public.v3_isolated_workspace('notice_summary','{}');if r->>'unread' is null then raise exception 'Notification count failed';end if;
 r:=public.v3_isolated_workspace('notice_read_all','{}');if r->>'unread' is distinct from '0' then raise exception 'Mark all failed';end if;
 -- Synthetic auth identity; all changes roll back and no emails are sent.
 insert into auth.users(id,email,aud,role,email_confirmed_at,created_at,updated_at,raw_user_meta_data,raw_app_meta_data) values(fresh,'fixture-signup@example.invalid','authenticated','authenticated',now(),now(),now(),'{"nimena_v3_signup":true}','{}');
 perform set_config('request.jwt.claim.sub',fresh::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',fresh,'role','authenticated','aal','aal1')::text,true);
 if not nimena_v3_config.enroll_confirmed_signup('test-2026-12-10') then raise exception 'Applicant enrollment failed';end if;
 if not exists(select 1 from nimena_v3_config.actors where user_id=fresh and role='applicant' and enabled) or exists(select 1 from public.user_roles where user_id=fresh and revoked_at is null) then raise exception 'Applicant isolation failed';end if;
 perform set_config('request.jwt.claim.sub',u::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','aal','aal2')::text,true);
 r:=public.v3_isolated_workspace('account_role_change',jsonb_build_object('user_id',fresh,'role','officer','office','secretariat','authority','Fixture appointment'));
 if r->>'id' is distinct from fresh::text or not nimena_v3_config.office_current(fresh,'secretariat') then raise exception 'Role reassignment failed';end if;
 r:=public.v3_isolated_workspace('account_status',jsonb_build_object('user_id',fresh,'enabled',false,'authority','Fixture suspension'));
 if r->>'id' is distinct from fresh::text or nimena_v3_config.office_current(fresh,'secretariat') then raise exception 'Suspension failed';end if;
end $test$;
select 'PASS: account management, invitation binding, enrollment, notification checks' as result;
rollback;
