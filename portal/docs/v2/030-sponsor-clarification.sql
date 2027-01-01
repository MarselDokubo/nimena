create table nimena_v2.sponsor_responses(id uuid primary key default gen_random_uuid(),endorsement_id uuid not null references nimena_v2.endorsements(id),actor_id uuid not null references auth.users(id),outcome text not null,attestation jsonb not null,created_at timestamptz not null default now());
create table nimena_v2.sponsor_messages(id uuid primary key default gen_random_uuid(),endorsement_id uuid not null references nimena_v2.endorsements(id),actor_id uuid not null references auth.users(id),direction text not null check(direction in ('sponsor','applicant')),message text not null check(length(btrim(message)) between 3 and 2000),created_at timestamptz not null default now());
alter table nimena_v2.sponsor_responses enable row level security;
alter table nimena_v2.sponsor_messages enable row level security;
revoke all on nimena_v2.sponsor_responses,nimena_v2.sponsor_messages from public,anon,authenticated;
CREATE OR REPLACE FUNCTION nimena_v2.sponsor_response(p_case uuid, p_version integer, p_request uuid, p_outcome text, p_attestation jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; e nimena_v2.endorsements%rowtype; k text; ev bigint;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or not nimena_v2.sponsor_can_read(p_case,p_version,null) or p_outcome is null or p_outcome not in ('endorsed','clarification_required','declined','withdrawn') then raise exception 'Current assigned sponsor with MFA required';end if;
 select en.* into e from nimena_v2.endorsements en join nimena_v2.directory d on d.person_id=en.person_id and d.user_id=actor where en.id=p_request and en.case_id=c.id and en.version=c.version for update of en;
 if not found or e.state not in ('requested','under_review','clarification_required','endorsed') or (e.state='endorsed' and p_outcome<>'withdrawn') or (e.state<>'endorsed' and p_outcome='withdrawn') then raise exception 'Invalid endorsement response';end if;
 if jsonb_typeof(p_attestation) is distinct from 'object' or octet_length(p_attestation::text)>16000 or length(btrim(coalesce(p_attestation->>'comments',''))) not between 3 and 2000 then raise exception 'Response comments required';end if;
 if p_outcome='clarification_required' and length(btrim(coalesce(p_attestation->>'clarification',''))) not between 3 and 2000 then raise exception 'Applicant-facing clarification required';end if;
 if p_outcome='endorsed' then
 if not p_attestation @> '{"supports":true,"reviewed_version":true,"conflict_free":true}'::jsonb then raise exception 'Explicit endorsement and conflict confirmation required';end if;
 foreach k in array array['relationship','acquaintance','capacity','professional_basis','character_competence','discrepancies'] loop
 if length(btrim(coalesce(p_attestation->>k,''))) not between 1 and 2000 then raise exception 'Missing KYC field: %',k;end if;
 end loop;
 if c.grade='fellow' and not p_attestation @> '{"knows_work_character":true,"fit_and_proper":true,"information_accurate":true}'::jsonb then raise exception 'All Fellowship attestations required';end if;
 end if;
 insert into nimena_v2.sponsor_responses(endorsement_id,actor_id,outcome,attestation) values(e.id,actor,p_outcome,p_attestation);
 if p_outcome='clarification_required' then insert into nimena_v2.sponsor_messages(endorsement_id,actor_id,direction,message) values(e.id,actor,'sponsor',btrim(p_attestation->>'clarification'));end if;
 update nimena_v2.endorsements set state=p_outcome,attestation=case when p_outcome='withdrawn' then attestation else p_attestation end,responded_at=now(),endorsed_at=case when p_outcome='endorsed' then now() else endorsed_at end where id=e.id;
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note,authority) values(c.id,c.version,actor,'sponsor','sponsor_'||p_outcome,c.stage,c.stage,'Sponsor response recorded; confidential notes retained separately.',jsonb_build_object('endorsement_id',e.id,'outcome',p_outcome)) returning id into ev;
 insert into nimena_v2.outbox(event_id,recipient_id,kind) values(ev,c.initiator_id,'sponsor_status_changed');
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.sponsor_owner_view(p_case uuid, p_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case and version=p_version and initiator_id=actor and applicant_id=actor and test_only and discarded_at is null and grade in ('corporate','fellow');
 if not found then raise exception 'Owned sponsorship application required';end if;
 return jsonb_build_object('clear',nimena_v2.sponsorship_clear(c.id),'editable',c.stage in ('draft','submitted','screening'),'eligible',coalesce((select jsonb_agg(jsonb_build_object('id',d.person_id,'name',d.display_name,'number',d.membership_number,'grade',d.grade,'fellowship',d.fellowship_source) order by d.display_name) from nimena_v2.directory d where nimena_v2.sponsor_eligible(c.id,d.person_id,true)),'[]'::jsonb),
 'requests',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'person_id',e.person_id,'slot',e.slot,'name',d.display_name,'state',e.state,'eligible',nimena_v2.sponsor_eligible(c.id,e.person_id,false),'requested_at',e.requested_at,'responded_at',e.responded_at,'messages',coalesce((select jsonb_agg(jsonb_build_object('direction',m.direction,'message',m.message,'created_at',m.created_at) order by m.created_at,m.id) from nimena_v2.sponsor_messages m where m.endorsement_id=e.id),'[]'::jsonb)) order by e.slot,e.requested_at desc) from nimena_v2.endorsements e join nimena_v2.directory d on d.person_id=e.person_id where e.case_id=c.id and e.version=c.version),'[]'::jsonb));
end $function$
;
CREATE OR REPLACE FUNCTION nimena_v2.sponsor_detail(p_case uuid, p_version integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); result jsonb;
begin
 if not nimena_v2.sponsor_can_read(p_case,p_version,null) then raise exception 'Current assigned sponsor with MFA required';end if;
 select jsonb_build_object('id',c.id,'version',c.version,'reference',c.reference,'grade',c.grade,'route',c.route,'stage',c.stage,'name',v.snapshot->>'full_name','qualifications',v.snapshot->'qualification_records','experience',v.snapshot->'experience_records','contributions',v.snapshot->>'contributions','request_id',e.id,'state',e.state,'messages',coalesce((select jsonb_agg(jsonb_build_object('direction',m.direction,'message',m.message,'created_at',m.created_at) order by m.created_at,m.id) from nimena_v2.sponsor_messages m where m.endorsement_id=e.id),'[]'::jsonb),'evidence',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'category',f.category,'name',split_part(f.object_path,'/',4),'scan_state',f.scan_state) order by f.id) from nimena_v2.evidence f where f.case_id=c.id and f.version=c.version and nimena_v2.sponsor_can_read(c.id,c.version,f.id)),'[]'::jsonb)) into result
 from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version join nimena_v2.endorsements e on e.case_id=c.id and e.version=c.version join nimena_v2.directory d on d.person_id=e.person_id and d.user_id=actor where c.id=p_case and e.state in ('requested','under_review','clarification_required','endorsed');
 insert into nimena_v2.events(case_id,version,actor_id,office,action,from_stage,to_stage,note) select id,version,actor,'sponsor','sponsor_view',stage,stage,'Assigned sponsor viewed limited current application information.' from nimena_v2.cases where id=p_case;
 return result;
end $function$
;
create function nimena_v2.respond_to_sponsor(p_case uuid,p_version integer,p_request uuid,p_message text) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; e nimena_v2.endorsements%rowtype;
begin
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.version<>p_version or c.initiator_id<>actor or c.applicant_id is distinct from actor or c.stage not in ('submitted','screening') or not c.test_only then raise exception 'Owned submitted sponsorship case required';end if;
 select * into e from nimena_v2.endorsements where id=p_request and case_id=c.id and version=c.version and state='clarification_required' for update;
 if not found or not nimena_v2.sponsor_eligible(c.id,e.person_id,false) or length(btrim(coalesce(p_message,''))) not between 3 and 2000 then raise exception 'Current clarification and response required';end if;
 insert into nimena_v2.sponsor_messages(endorsement_id,actor_id,direction,message) values(e.id,actor,'applicant',btrim(p_message));
 update nimena_v2.endorsements set state='requested' where id=e.id;
 perform nimena_v2.notify_sponsor(c.id,c.version,e.id,actor);
end $$;
create function public.v2_respond_to_sponsor(p_case uuid,p_version integer,p_request uuid,p_message text) returns void language sql security invoker set search_path='' as $$ select nimena_v2.respond_to_sponsor(p_case,p_version,p_request,p_message) $$;
revoke all on function nimena_v2.respond_to_sponsor(uuid,integer,uuid,text),public.v2_respond_to_sponsor(uuid,integer,uuid,text) from public,anon,authenticated;
grant execute on function nimena_v2.respond_to_sponsor(uuid,integer,uuid,text),public.v2_respond_to_sponsor(uuid,integer,uuid,text) to authenticated;
notify pgrst,'reload schema';