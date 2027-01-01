-- Shared-project boundary; apply 001-003 and this migration atomically.
-- No legacy record updates, no automatic V3 enrollment, no external email or charging.
create function nimena_v3_config.is_v3_identity() returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from nimena_v3_config.actors where user_id=auth.uid())$$;
revoke all on function nimena_v3_config.is_v3_identity() from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.is_v3_identity() to authenticated;
create function nimena_v3_config.guard_actor() returns trigger language plpgsql security definer set search_path='' as $$
begin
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
revoke all on function nimena_v3_config.guard_actor() from public,anon,authenticated,service_role;
create trigger v3_dedicated_actor before insert or update of user_id,enabled on nimena_v3_config.actors for each row execute function nimena_v3_config.guard_actor();
create function nimena_v3_config.guard_legacy_enrollment() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if exists(select 1 from nimena_v3_config.actors a where a.user_id=new.user_id) then
   if (tg_table_name='user_roles' and (to_jsonb(new)->>'revoked_at') is null)
   or tg_table_name in ('test_access','appointments') then raise exception 'V3 identity cannot receive legacy enrollment' using errcode='42501';end if;
 end if;
 return new;
end$$;
revoke all on function nimena_v3_config.guard_legacy_enrollment() from public,anon,authenticated,service_role;
create trigger v3_block_legacy_role before insert or update on public.user_roles for each row execute function nimena_v3_config.guard_legacy_enrollment();
create trigger v3_block_v2_access before insert or update on nimena_v2.test_access for each row execute function nimena_v3_config.guard_legacy_enrollment();
create trigger v3_block_v2_appointment before insert or update on nimena_v2.appointments for each row execute function nimena_v3_config.guard_legacy_enrollment();
do $$declare t text;begin foreach t in array array['application_drafts','application_workflow_events','audit_events','eligibility_rules','membership_applications','membership_grades','membership_routes','policy_versions','test_finance_records','test_membership_records','user_roles','users'] loop
 execute format('create policy v3_identity_excluded on public.%I as restrictive for all to authenticated using (not (select nimena_v3_config.is_v3_identity())) with check (not (select nimena_v3_config.is_v3_identity()))',t);
end loop;end$$;
create policy v3_identity_excluded on storage.objects as restrictive for all to authenticated using (not (select nimena_v3_config.is_v3_identity())) with check (not (select nimena_v3_config.is_v3_identity()));
create function nimena_v3_config.shared_dispatch(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from nimena_v3_config.actors a where a.user_id=u and a.enabled)
 or exists(select 1 from public.user_roles r where r.user_id=u and r.revoked_at is null)
 or exists(select 1 from nimena_v2.test_access t where t.user_id=u)
 or exists(select 1 from nimena_v2.appointments a where a.user_id=u)
 then raise exception 'Dedicated V3 test actor required' using errcode='42501'; end if;
 return nimena_v3_config.phase3(op,p);
end$$;
revoke all on function nimena_v3_config.shared_dispatch(text,jsonb),nimena_v3_config.phase3(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.shared_dispatch(text,jsonb) to authenticated;
create or replace function public.v3_isolated_workspace(op text,p jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select nimena_v3_config.shared_dispatch(op,p)$$;
revoke all on function public.v3_mail_claim(uuid,text[]),public.v3_mail_finish(uuid,text),nimena_v3_config.mail_claim(uuid,text[]),nimena_v3_config.mail_finish(uuid,text) from public,anon,authenticated,service_role;
revoke usage on schema nimena_v3_config from service_role;
