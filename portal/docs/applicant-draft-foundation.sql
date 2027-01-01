create table public.application_drafts (
user_id uuid primary key references public.users(id) on delete cascade,
full_name text not null default '' check (char_length(full_name)<=150),
telephone text not null default '' check (char_length(telephone)<=40),
qualification text not null default '' check (char_length(qualification)<=2000),
experience text not null default '' check (char_length(experience)<=4000),
created_at timestamptz not null default now(),
updated_at timestamptz not null default now()
);
alter table public.application_drafts enable row level security;
revoke all on public.application_drafts from public, anon, authenticated;
grant select on public.application_drafts to authenticated;
grant insert(user_id,full_name,telephone,qualification,experience), update(full_name,telephone,qualification,experience) on public.application_drafts to authenticated;
create policy applicant_read on public.application_drafts for select to authenticated using (user_id=(select auth.uid()) and exists(select 1 from public.user_roles r where r.user_id=(select auth.uid()) and r.role='applicant' and r.revoked_at is null));
create policy applicant_insert on public.application_drafts for insert to authenticated with check (user_id=(select auth.uid()) and exists(select 1 from public.user_roles r where r.user_id=(select auth.uid()) and r.role='applicant' and r.revoked_at is null));
create policy applicant_update on public.application_drafts for update to authenticated using (user_id=(select auth.uid()) and exists(select 1 from public.user_roles r where r.user_id=(select auth.uid()) and r.role='applicant' and r.revoked_at is null)) with check (user_id=(select auth.uid()) and exists(select 1 from public.user_roles r where r.user_id=(select auth.uid()) and r.role='applicant' and r.revoked_at is null));
create function nimena_private.touch_application_draft() returns trigger language plpgsql set search_path='' as $$ begin new.updated_at=now(); return new; end; $$;
revoke all on function nimena_private.touch_application_draft() from public,anon,authenticated;
create trigger touch_application_draft before update on public.application_drafts for each row execute function nimena_private.touch_application_draft();