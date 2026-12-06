create function nimena_private.grant_test_member_role() returns trigger language plpgsql security definer set search_path='' as $$
begin
if not exists(select 1 from public.membership_applications a join public.test_finance_records f on f.application_id=a.id where a.id=new.application_id and a.applicant_id=new.user_id and a.test_only and a.status='test_approved' and f.verified_at is not null) then raise exception 'Approved and cleared test application required'; end if;
insert into public.user_roles(user_id,role,granted_by) values(new.user_id,'member',auth.uid()) on conflict(user_id,role) do update set revoked_at=null,granted_at=now(),granted_by=excluded.granted_by;
return new;
end $$;
revoke all on function nimena_private.grant_test_member_role() from public,anon,authenticated;
create trigger activate_test_member_role after insert on public.test_membership_records for each row execute function nimena_private.grant_test_member_role();
insert into public.user_roles(user_id,role) select m.user_id,'member' from public.test_membership_records m join public.membership_applications a on a.id=m.application_id and a.applicant_id=m.user_id join public.test_finance_records f on f.application_id=a.id where a.test_only and a.status='test_approved' and f.verified_at is not null on conflict(user_id,role) do update set revoked_at=null,granted_at=now();
alter policy test_member_read on public.test_membership_records using(user_id=(select auth.uid()) or ((select auth.jwt()->>'aal')='aal2' and exists(select 1 from public.user_roles where user_id=(select auth.uid()) and revoked_at is null and role in ('membership_officer','system_admin'))));
alter policy test_finance_read on public.test_finance_records using(exists(select 1 from public.membership_applications a where a.id=application_id and a.applicant_id=(select auth.uid())) or ((select auth.jwt()->>'aal')='aal2' and exists(select 1 from public.user_roles where user_id=(select auth.uid()) and revoked_at is null and role in ('finance_officer','system_admin','membership_officer'))));
