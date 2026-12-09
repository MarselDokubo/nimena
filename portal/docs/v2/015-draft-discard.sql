alter table nimena_v2.cases add column if not exists discarded_at timestamptz;
create or replace function nimena_v2.discard_draft(p_case uuid,p_version integer) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.initiator_id<>actor or c.stage<>'draft' or c.version<>p_version or c.discarded_at is not null or not c.test_only or not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then raise exception 'Editable owned draft required'; end if;
 if exists(select 1 from nimena_v2.versions where case_id=c.id and submitted_at is not null) then raise exception 'Submitted records cannot be deleted'; end if;
 update nimena_v2.cases set stage='withdrawn', discarded_at=now() where id=c.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note) values(c.id,c.version,actor,'initiator','discard_draft','draft','withdrawn','Unsubmitted draft removed from applicant workspace; retained for controlled-test audit');
end $$;
revoke all on function nimena_v2.discard_draft(uuid,integer) from public,anon,authenticated;
grant execute on function nimena_v2.discard_draft(uuid,integer) to authenticated;
create or replace function public.v2_discard_draft(p_case uuid,p_version integer) returns void language sql security invoker set search_path='' as $$ select nimena_v2.discard_draft(p_case,p_version) $$;
revoke all on function public.v2_discard_draft(uuid,integer) from public,anon,authenticated;
grant execute on function public.v2_discard_draft(uuid,integer) to authenticated;
CREATE OR REPLACE FUNCTION nimena_v2.dashboard()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare u uuid:=nimena_v2.verified_actor(); offices jsonb; own_cases jsonb; assigned jsonb;
begin
 select coalesce(jsonb_agg(office order by office),'[]'::jsonb) into offices from nimena_v2.appointments where user_id=u and revoked_at is null and starts_at<=now() and (ends_at is null or ends_at>now());
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) into own_cases from
 (select c.id,c.reference,c.grade,c.route,c.stage,c.version,c.created_at,v.snapshot from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version where c.initiator_id=u and c.discarded_at is null order by c.created_at desc limit 100) x;
 assigned:='[]'::jsonb;
 if (auth.jwt()->>'aal')='aal2' then
 select coalesce(jsonb_agg(to_jsonb(x) order by x.reference),'[]'::jsonb) into assigned from
 (select c.id,c.reference,c.grade,c.route,c.stage,c.version,a.office from nimena_v2.assignments a join nimena_v2.cases c on c.id=a.case_id join nimena_v2.appointments ap on ap.user_id=a.user_id and ap.office=a.office where a.user_id=u and a.revoked_at is null and ap.revoked_at is null and ap.starts_at<=now() and (ap.ends_at is null or ap.ends_at>now()) and (a.office not in ('committee','committee_chair','board','board_chair') or (a.office in ('committee','committee_chair') and c.grade in ('student','graduate','associate','corporate')) or (a.office in ('board','board_chair') and c.grade in ('fellow','honorary'))) order by c.reference limit 200) x;
 end if;
 return jsonb_build_object('offices',offices,'own_cases',own_cases,'assigned',assigned);
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.owns_storage_case(p_path text, p_write boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid();
begin
 if actor is null or split_part(p_path,'/',1)<>actor::text or cardinality(string_to_array(p_path,'/'))<>4 or split_part(p_path,'/',3) not in ('passport','academic','enrolment','professional','employment','competency','sea_service','safety','portfolio','reference','cpd','other') or split_part(p_path,'/',4) !~ '^[0-9a-f-]{36}_[A-Za-z0-9_-]{1,90}[.](jpg|png|pdf)$' or (split_part(p_path,'/',3)='passport' and split_part(p_path,'/',4) !~ '[.](jpg|png)$') then return false; end if;
 if not exists(select 1 from auth.users where id=actor and email_confirmed_at is not null and not is_anonymous and (banned_until is null or banned_until<=now())) then return false; end if;
 if not exists(select 1 from nimena_v2.test_access where user_id=actor and enabled) or not exists(select 1 from public.user_roles where user_id=actor and role='applicant' and revoked_at is null) then return false; end if;
 if p_write then
  perform 1 from nimena_v2.cases c where c.id::text=split_part(p_path,'/',2) and c.initiator_id=actor and c.test_only and c.discarded_at is null and c.stage='draft' for update;
  return found;
 end if;
 return exists(select 1 from nimena_v2.cases c where c.id::text=split_part(p_path,'/',2) and c.initiator_id=actor and c.test_only and c.discarded_at is null);
end $function$
;
notify pgrst,'reload schema';