create or replace function nimena_v2.owns_storage_case(p_path text,p_write boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if actor is null or split_part(p_path,'/',1)<>actor::text or cardinality(string_to_array(p_path,'/'))<>4 or split_part(p_path,'/',3) not in ('passport','academic','enrolment','professional','employment','competency','sea_service','safety','portfolio','reference','cpd','other') or split_part(p_path,'/',4) !~ '^[0-9a-f-]{36}_[A-Za-z0-9_-]{1,90}[.](jpg|png|pdf)$' or (split_part(p_path,'/',3)='passport' and split_part(p_path,'/',4) !~ '[.](jpg|png)$') then return false; end if;
 if not exists(select 1 from auth.users where id=actor and email_confirmed_at is not null and not is_anonymous and (banned_until is null or banned_until<=now())) then return false; end if;
 if not exists(select 1 from nimena_v2.test_access where user_id=actor and enabled) or not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then return false; end if;
 if p_write then
  perform 1 from nimena_v2.cases c where c.id::text=split_part(p_path,'/',2) and c.initiator_id=actor and c.test_only and c.stage='draft' for update;
  return found;
 end if;
 return exists(select 1 from nimena_v2.cases c where c.id::text=split_part(p_path,'/',2) and c.initiator_id=actor and c.test_only);
end $$;
revoke all on function nimena_v2.owns_storage_case(text,boolean) from public,anon;
grant execute on function nimena_v2.owns_storage_case(text,boolean) to authenticated;