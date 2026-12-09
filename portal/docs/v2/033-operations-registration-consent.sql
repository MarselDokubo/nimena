create table nimena_v2.operations_audit(id bigint generated always as identity primary key,actor_id uuid references auth.users(id),action text not null,details jsonb not null default '{}'::jsonb,created_at timestamptz not null default now());
alter table nimena_v2.operations_audit enable row level security;
revoke all on nimena_v2.operations_audit from public,anon,authenticated;
create function nimena_v2.enroll_confirmed_test_signup(p_user uuid,p_privacy_version text) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if length(btrim(coalesce(p_privacy_version,''))) not between 3 and 100 or not exists(select 1 from auth.users u where u.id=p_user and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and u.created_at>now()-interval '24 hours') or not exists(select 1 from public.user_roles where user_id=p_user and role='applicant' and revoked_at is null) or exists(select 1 from public.user_roles where user_id=p_user and role<>'applicant' and revoked_at is null) then return false;end if;
 -- Never re-enable a previously disabled account.
 insert into nimena_v2.test_access(user_id,enabled) values(p_user,true) on conflict do nothing;
 if not found then return exists(select 1 from nimena_v2.test_access where user_id=p_user and enabled);end if;
 insert into nimena_v2.operations_audit(actor_id,action,details) values(p_user,'confirmed_test_registration',jsonb_build_object('privacy_version',p_privacy_version,'test_only',true));
 return true;
end $$;
create function public.v2_enroll_confirmed_test_signup(p_user uuid,p_privacy_version text) returns boolean language sql security invoker set search_path='' as $$ select nimena_v2.enroll_confirmed_test_signup(p_user,p_privacy_version) $$;
revoke all on function nimena_v2.enroll_confirmed_test_signup(uuid,text),public.v2_enroll_confirmed_test_signup(uuid,text) from public,anon,authenticated;
grant execute on function nimena_v2.enroll_confirmed_test_signup(uuid,text),public.v2_enroll_confirmed_test_signup(uuid,text) to service_role;
create function nimena_v2.operations_overview() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); admin boolean;
begin
 admin:=exists(select 1 from public.user_roles where user_id=actor and role='system_admin' and revoked_at is null);
 if auth.jwt()->>'aal' is distinct from 'aal2' or not (admin or exists(select 1 from nimena_v2.appointments where user_id=actor and office='auditor' and revoked_at is null and starts_at<=now() and (ends_at is null or ends_at>now()))) then raise exception 'Authorized administration or auditor MFA required';end if;
 return jsonb_build_object(
 'cases',coalesce((select jsonb_agg(to_jsonb(x) order by x.grade,x.stage) from (select grade,stage,count(*) as count from nimena_v2.cases where discarded_at is null group by grade,stage) x),'[]'::jsonb),
 'appointments',coalesce((select jsonb_agg(to_jsonb(x) order by x.office) from (select office,count(*) as count from nimena_v2.appointments where revoked_at is null and starts_at<=now() and (ends_at is null or ends_at>now()) group by office) x),'[]'::jsonb),
 'notifications',coalesce((select jsonb_agg(to_jsonb(x)) from (select state,count(*) as count from nimena_v2.outbox group by state) x),'[]'::jsonb),
 'documents',coalesce((select jsonb_agg(to_jsonb(x)) from (select scan_state,count(*) as count from nimena_v2.evidence group by scan_state) x),'[]'::jsonb),
 'tariffs',coalesce((select jsonb_agg(jsonb_build_object('grade',grade,'fee_code',fee_code,'amount_kobo',amount_kobo,'currency',currency,'timing',timing,'enabled',enabled,'effective_from',effective_from,'authority',authority) order by grade,fee_code) from nimena_v2.tariffs),'[]'::jsonb),
 'directory_count',(select count(*) from nimena_v2.directory),'opt_in_count',(select count(*) from nimena_v2.directory where available and financial_valid_until>now()),
 'members',(select count(*) from nimena_v2.register),'certificate_templates',(select count(*) from nimena_v2.certificate_templates where approved_at is not null),
 'payments',coalesce((select jsonb_agg(to_jsonb(x)) from (select state,count(*) as count from nimena_v2.paystack_test_payments group by state) x),'[]'::jsonb),
 'audit',coalesce((select jsonb_agg(to_jsonb(x) order by x.id desc) from (select e.id,c.reference,e.version,e.office,e.action,e.from_stage,e.to_stage,e.created_at from nimena_v2.events e join nimena_v2.cases c on c.id=e.case_id order by e.id desc limit 100) x),'[]'::jsonb),
 'operations',coalesce((select jsonb_agg(to_jsonb(x) order by x.id desc) from (select id,action,created_at from nimena_v2.operations_audit order by id desc limit 100) x),'[]'::jsonb)
 );
end $$;
create function public.v2_operations_overview() returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.operations_overview() $$;
revoke all on function nimena_v2.operations_overview(),public.v2_operations_overview() from public,anon,authenticated;
grant execute on function nimena_v2.operations_overview(),public.v2_operations_overview() to authenticated;
create function nimena_v2.directory_self_status() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); d nimena_v2.directory%rowtype;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' or not exists(select 1 from public.user_roles where user_id=actor and role='member' and revoked_at is null) then raise exception 'Verified member MFA required';end if;
 select * into d from nimena_v2.directory where user_id=actor;
 if not found then return jsonb_build_object('registered',false);end if;
 return jsonb_build_object('registered',true,'available',d.available,'grade',d.grade,'membership_number',d.membership_number,'financial_valid_until',d.financial_valid_until,'fellowship_source',d.fellowship_source,'fellowship_verified_until',d.fellowship_verified_until,'eligible',d.financial_valid_until>now() and (d.grade='corporate' or (d.fellowship_source in ('NIMENA','NSE') and d.fellowship_verified_until>now())));
end $$;
create function nimena_v2.set_directory_availability(p_available boolean,p_consent boolean) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); d nimena_v2.directory%rowtype;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' or not exists(select 1 from public.user_roles where user_id=actor and role='member' and revoked_at is null) or p_available is null then raise exception 'Verified member MFA required';end if;
 select * into d from nimena_v2.directory where user_id=actor for update;
 if not found then raise exception 'Verified directory record required';end if;
 if p_available and (p_consent is distinct from true or d.financial_valid_until<=now() or not coalesce(d.grade='corporate' or (d.fellowship_source in ('NIMENA','NSE') and d.fellowship_verified_until>now()),false)) then raise exception 'Current verified eligibility and opt-in consent required';end if;
 update nimena_v2.directory set available=p_available where person_id=d.person_id;
 insert into nimena_v2.operations_audit(actor_id,action,details) values(actor,case when p_available then 'sponsor_directory_opt_in' else 'sponsor_directory_pause' end,jsonb_build_object('person_id',d.person_id,'available',p_available));
end $$;
create function public.v2_directory_self_status() returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.directory_self_status() $$;
create function public.v2_set_directory_availability(p_available boolean,p_consent boolean) returns void language sql security invoker set search_path='' as $$ select nimena_v2.set_directory_availability(p_available,p_consent) $$;
revoke all on function nimena_v2.directory_self_status(),nimena_v2.set_directory_availability(boolean,boolean),public.v2_directory_self_status(),public.v2_set_directory_availability(boolean,boolean) from public,anon,authenticated;
grant execute on function nimena_v2.directory_self_status(),nimena_v2.set_directory_availability(boolean,boolean),public.v2_directory_self_status(),public.v2_set_directory_availability(boolean,boolean) to authenticated;
notify pgrst,'reload schema';