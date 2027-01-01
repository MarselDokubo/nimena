-- Staged: self-enrolment of newly confirmed applicants only. Disabled by default.
begin;
create table nimena_v3_config.registration_policy(
 singleton boolean primary key default true check(singleton),enabled boolean not null default false,
 privacy_version text not null check(privacy_version~'^[A-Za-z0-9._-]{3,100}$'),
 authority text not null check(length(btrim(authority))>=3));
create table nimena_v3_config.registration_consents(
 user_id uuid primary key references auth.users(id),privacy_version text not null,recorded_at timestamptz not null default now());
alter table nimena_v3_config.registration_policy enable row level security;
alter table nimena_v3_config.registration_consents enable row level security;
revoke all on nimena_v3_config.registration_policy,nimena_v3_config.registration_consents from public,anon,authenticated,service_role;
create function nimena_v3_config.enroll_confirmed_signup(p_privacy_version text) returns boolean
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from nimena_v3_config.registration_policy p where singleton and enabled and privacy_version=p_privacy_version) then return false;end if;
 -- Lock identity to serialize duplicate enrolments.
 perform 1 from auth.users x where x.id=u and x.email_confirmed_at is not null and not coalesce(x.is_anonymous,false)
 and (x.banned_until is null or x.banned_until<now()) and x.created_at>now()-interval '24 hours' for update;
 if not found then return false;end if;
 if exists(select 1 from public.user_roles r where r.user_id=u and r.revoked_at is null)
 or exists(select 1 from nimena_v2.test_access t where t.user_id=u)
 or exists(select 1 from nimena_v2.appointments a where a.user_id=u)
 or exists(select 1 from nimena_v3_config.dual_test_identities d where d.user_id=u) then return false;end if;
 if exists(select 1 from nimena_v3_config.actors a where a.user_id=u) then
 return exists(select 1 from nimena_v3_config.actors a join nimena_v3_config.registration_consents c on c.user_id=a.user_id where a.user_id=u and a.role='applicant' and a.enabled and c.privacy_version=p_privacy_version);end if;
 insert into nimena_v3_config.actors(user_id,role,enabled) values(u,'applicant',true);
 insert into nimena_v3_config.registration_consents(user_id,privacy_version) values(u,p_privacy_version);
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,'confirmed_public_test_registration',u);
 return true;
end$$;
create function public.v3_enroll_confirmed_signup(p_privacy_version text) returns boolean language sql security invoker set search_path='' as $$select nimena_v3_config.enroll_confirmed_signup(p_privacy_version)$$;
revoke all on function nimena_v3_config.enroll_confirmed_signup(text),public.v3_enroll_confirmed_signup(text) from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.enroll_confirmed_signup(text),public.v3_enroll_confirmed_signup(text) to authenticated;
commit;
