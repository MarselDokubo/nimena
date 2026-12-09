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
 (select c.id,c.reference,c.grade,c.route,c.stage,c.version,a.office,case when nimena_v2.can_review_case(c.id,c.version,a.office) then v.snapshot->>'full_name' else null end as applicant_name,case when nimena_v2.can_review_case(c.id,c.version,a.office) then v.submitted_at else null end as submitted_at from nimena_v2.assignments a join nimena_v2.cases c on c.id=a.case_id join nimena_v2.versions v on v.case_id=c.id and v.version=c.version join nimena_v2.appointments ap on ap.user_id=a.user_id and ap.office=a.office where a.user_id=u and a.revoked_at is null and c.discarded_at is null and c.initiator_id<>u and c.applicant_id is distinct from u and not exists(select 1 from nimena_v2.recusal r where r.case_id=c.id and r.actor_id=u) and ap.revoked_at is null and ap.starts_at<=now() and (ap.ends_at is null or ap.ends_at>now()) and (a.office not in ('committee','committee_chair','board','board_chair') or (a.office in ('committee','committee_chair') and c.grade in ('student','graduate','associate','corporate')) or (a.office in ('board','board_chair') and c.grade in ('fellow','honorary'))) order by c.reference limit 200) x;
 end if;
 return jsonb_build_object('offices',offices,'own_cases',own_cases,'assigned',assigned);
end $function$
;
notify pgrst,'reload schema';