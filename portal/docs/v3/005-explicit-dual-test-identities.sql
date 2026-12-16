-- Explicitly approved dual-environment test identities. No automatic legacy enrollment.
create table nimena_v3_config.dual_test_identities (
 user_id uuid primary key references auth.users(id),
 allowed_role text not null check(allowed_role in ('applicant','nominator','reviewer','benefactor')),
 approved_at timestamptz not null default now()
);
alter table nimena_v3_config.dual_test_identities enable row level security;
revoke all on nimena_v3_config.dual_test_identities from public, anon, authenticated, service_role;
create or replace function nimena_v3_config.guard_actor() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if exists(select 1 from nimena_v3_config.dual_test_identities d where d.user_id=new.user_id) then
  if not exists(select 1 from nimena_v3_config.dual_test_identities d where d.user_id=new.user_id and d.allowed_role=new.role) then
   raise exception 'Dual test role differs from approved role' using errcode='42501';
  end if;
  return new;
 end if;
 if exists(select 1 from public.user_roles r where r.user_id=new.user_id and r.revoked_at is null)
 or exists(select 1 from nimena_v2.test_access t where t.user_id=new.user_id)
 or exists(select 1 from nimena_v2.appointments a where a.user_id=new.user_id)
 or exists(select 1 from nimena_v2.register r where r.user_id=new.user_id)
 or exists(select 1 from public.application_drafts d where d.user_id=new.user_id)
 or exists(select 1 from public.membership_applications a where a.applicant_id=new.user_id)
 or exists(select 1 from public.test_membership_records r where r.user_id=new.user_id)
 then raise exception 'V3 requires a dedicated account without legacy enrollment or records' using errcode='42501'; end if;
 return new;
end$$;
drop trigger v3_dedicated_actor on nimena_v3_config.actors;
create trigger v3_dedicated_actor before insert or update of user_id,enabled,role on nimena_v3_config.actors for each row execute function nimena_v3_config.guard_actor();
create or replace function nimena_v3_config.guard_legacy_enrollment() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if exists(select 1 from nimena_v3_config.actors a where a.user_id=new.user_id)
 and not exists(select 1 from nimena_v3_config.dual_test_identities d where d.user_id=new.user_id) then
   if (tg_table_name='user_roles' and (to_jsonb(new)->>'revoked_at') is null)
   or tg_table_name in ('test_access','appointments') then raise exception 'V3 identity cannot receive legacy enrollment' using errcode='42501';end if;
 end if;
 return new;
end$$;
-- Existing legacy RLS policies continue excluding dedicated V3 identities.
-- Approved dual identities retain only their pre-existing V2 permissions.
create or replace function nimena_v3_config.is_v3_identity() returns boolean
language sql stable security definer set search_path='' as $$
select exists(select 1 from nimena_v3_config.actors where user_id=auth.uid())
 and not exists(select 1 from nimena_v3_config.dual_test_identities where user_id=auth.uid())
$$;
create or replace function nimena_v3_config.shared_dispatch(op text,p jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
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
 return nimena_v3_config.phase3(op,p);
end$$;
revoke all on function nimena_v3_config.guard_actor(),nimena_v3_config.guard_legacy_enrollment() from public,anon,authenticated,service_role;
revoke all on function nimena_v3_config.is_v3_identity(),nimena_v3_config.shared_dispatch(text,jsonb) from public,anon,service_role;
grant execute on function nimena_v3_config.is_v3_identity(),nimena_v3_config.shared_dispatch(text,jsonb) to authenticated;
