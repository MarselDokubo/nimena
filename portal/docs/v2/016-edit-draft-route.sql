create or replace function nimena_v2.change_draft_route(p_case uuid,p_version integer,p_grade text,p_route text) returns integer language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; v nimena_v2.versions%rowtype; next_version integer; next_snapshot jsonb;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.initiator_id<>actor or c.applicant_id is distinct from actor or c.stage<>'draft' or c.version<>p_version or c.discarded_at is not null or not c.test_only or c.intake<>'application' or not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Editable owned draft required'; end if;
 if p_grade not in ('student','graduate','associate','corporate','fellow') or not exists(select 1 from public.membership_routes where policy_code='schedule3-draft-2026' and grade_code=p_grade and code=p_route) then raise exception 'Recognized membership route required'; end if;
 if exists(select 1 from nimena_v2.versions where case_id=c.id and submitted_at is not null) then raise exception 'Submitted records cannot be changed'; end if;
 select * into strict v from nimena_v2.versions where case_id=c.id and version=c.version;
 if c.grade=p_grade and c.route=p_route then return c.version; end if;
 next_version:=c.version+1;
 next_snapshot:=jsonb_set(v.snapshot,'{completed_sections}',coalesce((select jsonb_agg(x) from jsonb_array_elements_text(case when jsonb_typeof(v.snapshot->'completed_sections')='array' then v.snapshot->'completed_sections' else '[]'::jsonb end) x where x not in ('documents','review','maritime','sea','grade')),'[]'::jsonb)||'["grade"]'::jsonb,true);
 insert into nimena_v2.versions(case_id,version,snapshot) values(c.id,next_version,next_snapshot);
 update nimena_v2.cases set grade=p_grade,route=p_route,version=next_version where id=c.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note) values(c.id,next_version,actor,'initiator','change_draft_route','draft','draft','Draft grade and route changed from '||c.grade||'/'||c.route||' to '||p_grade||'/'||p_route||'; documents and route-specific sections require reconfirmation.');
 return next_version;
end $$;
revoke all on function nimena_v2.change_draft_route(uuid,integer,text,text) from public,anon,authenticated;
grant execute on function nimena_v2.change_draft_route(uuid,integer,text,text) to authenticated;
create or replace function public.v2_change_draft_route(p_case uuid,p_version integer,p_grade text,p_route text) returns integer language sql security invoker set search_path='' as $$ select nimena_v2.change_draft_route(p_case,p_version,p_grade,p_route) $$;
revoke all on function public.v2_change_draft_route(uuid,integer,text,text) from public,anon,authenticated;
grant execute on function public.v2_change_draft_route(uuid,integer,text,text) to authenticated;
notify pgrst,'reload schema';