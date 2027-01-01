-- Development-only API adapter. Execute after 001–006 on an isolated database.
-- Expose narrow invoker wrappers, not the private tables.
create function nimena_v2.verified_actor() returns uuid language plpgsql stable set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from auth.users where id=u and email_confirmed_at is not null and not is_anonymous and (banned_until is null or banned_until<=now())) then raise exception 'Verified account required'; end if;
 return u;
end $$;
create function nimena_v2.dashboard() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=nimena_v2.verified_actor(); offices jsonb; own_cases jsonb; assigned jsonb;
begin
 select coalesce(jsonb_agg(office order by office),'[]'::jsonb) into offices from nimena_v2.appointments where user_id=u and revoked_at is null and starts_at<=now() and (ends_at is null or ends_at>now());
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) into own_cases from
 (select c.id,c.reference,c.grade,c.route,c.stage,c.version,c.created_at,v.snapshot from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version where c.initiator_id=u order by c.created_at desc limit 100) x;
 assigned:='[]'::jsonb;
 if (auth.jwt()->>'aal')='aal2' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.reference),'[]'::jsonb) into assigned from
 (select c.id,c.reference,c.grade,c.route,c.stage,c.version,a.office from nimena_v2.assignments a join nimena_v2.cases c on c.id=a.case_id join nimena_v2.appointments ap on ap.user_id=a.user_id and ap.office=a.office where a.user_id=u and a.revoked_at is null and ap.revoked_at is null and ap.starts_at<=now() and (ap.ends_at is null or ap.ends_at>now()) and (a.office not in ('committee','committee_chair','board','board_chair') or (a.office in ('committee','committee_chair') and c.grade in ('student','graduate','associate','corporate')) or (a.office in ('board','board_chair') and c.grade in ('fellow','honorary'))) order by c.reference limit 200) x;
 end if;
 return jsonb_build_object('offices',offices,'own_cases',own_cases,'assigned',assigned);
end $$;
create function nimena_v2.draft_create_api(p_grade text,p_route text,p_snapshot jsonb) returns uuid language plpgsql security definer set search_path='' as $$
begin
 perform nimena_v2.verified_actor();
 if not exists(select 1 from public.membership_routes where grade_code=p_grade and code=p_route) then raise exception 'Recognized membership route required'; end if;
 return nimena_v2.create_draft(p_grade,p_route,p_snapshot);
end $$;
create function nimena_v2.draft_save_api(p_case uuid,p_version integer,p_snapshot jsonb) returns void language plpgsql security definer set search_path='' as $$
begin perform nimena_v2.verified_actor(); perform nimena_v2.save_draft(p_case,p_version,p_snapshot); end $$;
create function nimena_v2.draft_submit_api(p_case uuid,p_version integer,p_declaration text) returns text language plpgsql security definer set search_path='' as $$
begin perform nimena_v2.verified_actor(); return nimena_v2.submit_draft(p_case,p_version,p_declaration); end $$;
create function nimena_v2.decision_api(p_case uuid,p_version integer,p_office text,p_action text,p_note text,p_conflict_free boolean) returns text language plpgsql security definer set search_path='' as $$
begin perform nimena_v2.verified_actor(); return nimena_v2.advance(p_case,p_version,p_office,p_action,p_note,p_conflict_free); end $$;
create function public.v2_dashboard() returns jsonb language sql set search_path='' as $$ select nimena_v2.dashboard() $$;
create function public.v2_create_draft(p_grade text,p_route text,p_snapshot jsonb) returns uuid language sql set search_path='' as $$ select nimena_v2.draft_create_api(p_grade,p_route,p_snapshot) $$;
create function public.v2_save_draft(p_case uuid,p_version integer,p_snapshot jsonb) returns void language sql set search_path='' as $$ select nimena_v2.draft_save_api(p_case,p_version,p_snapshot) $$;
create function public.v2_submit_draft(p_case uuid,p_version integer,p_declaration text) returns text language sql set search_path='' as $$ select nimena_v2.draft_submit_api(p_case,p_version,p_declaration) $$;
create function public.v2_decision(p_case uuid,p_version integer,p_office text,p_action text,p_note text,p_conflict_free boolean) returns text language sql set search_path='' as $$ select nimena_v2.decision_api(p_case,p_version,p_office,p_action,p_note,p_conflict_free) $$;
revoke all on all functions in schema nimena_v2 from public,anon,authenticated;
grant usage on schema nimena_v2 to authenticated;
grant execute on function nimena_v2.dashboard(),nimena_v2.draft_create_api(text,text,jsonb),nimena_v2.draft_save_api(uuid,integer,jsonb),nimena_v2.draft_submit_api(uuid,integer,text),nimena_v2.decision_api(uuid,integer,text,text,text,boolean) to authenticated;
revoke all on function public.v2_dashboard(),public.v2_create_draft(text,text,jsonb),public.v2_save_draft(uuid,integer,jsonb),public.v2_submit_draft(uuid,integer,text),public.v2_decision(uuid,integer,text,text,text,boolean) from public,anon,authenticated;
grant execute on function public.v2_dashboard(),public.v2_create_draft(text,text,jsonb),public.v2_save_draft(uuid,integer,jsonb),public.v2_submit_draft(uuid,integer,text),public.v2_decision(uuid,integer,text,text,text,boolean) to authenticated;
