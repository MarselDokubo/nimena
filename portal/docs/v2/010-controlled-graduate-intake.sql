-- Controlled Graduate intake: structural validation only, never professional approval.
create or replace function nimena_v2.draft_submit_api(p_case uuid,p_version integer,p_declaration text) returns text language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; v nimena_v2.versions%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.initiator_id<>actor or c.stage<>'draft' or c.version<>p_version then raise exception 'Editable draft required'; end if;
 select * into strict v from nimena_v2.versions where case_id=c.id and version=c.version;
 if c.test_only and c.grade='graduate' and c.route='GM1' then
 if not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Applicant role required'; end if;
 if exists(select 1 from nimena_v2.tariffs where grade=c.grade and timing='initial' and enabled) then raise exception 'Initial payment clearance required'; end if;
 if exists(select 1 from unnest(array['full_name','telephone','qualifications','experience']) k where length(btrim(coalesce(v.snapshot->>k,'')))=0) then raise exception 'Complete required fields'; end if;
 insert into nimena_v2.clearances(case_id,version,kind,verified_by,authority,details)
 values(c.id,c.version,'intake',actor,'Controlled GM1 structural test only',jsonb_build_object('test_only',true,'structural_validation',true)),(c.id,c.version,'initial_finance',actor,'Controlled GM1 test; no real payment or tariff waiver',jsonb_build_object('test_only',true,'no_enabled_initial_tariff',true))
 on conflict(case_id,version,kind) do nothing;
 end if;
 return nimena_v2.submit_draft(p_case,p_version,p_declaration);
end $$;
revoke all on function nimena_v2.draft_submit_api(uuid,integer,text) from public,anon;
grant execute on function nimena_v2.draft_submit_api(uuid,integer,text) to authenticated;
