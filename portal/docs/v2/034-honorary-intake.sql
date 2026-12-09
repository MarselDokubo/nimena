
-- Controlled Honorary Fellowship intake staging. No membership case/clearance is created here.
create table nimena_v2.honorary_intake (
 id uuid primary key default gen_random_uuid(),
 reference text not null unique default ('NIM-HON-TEST-'||upper(replace(gen_random_uuid()::text,'-',''))),
 initiator_id uuid not null references auth.users(id),
 pathway text not null check(pathway in ('fellow_led','council_led')),
 version integer not null default 1 check(version>0),
 stage text not null default 'draft' check(stage in ('draft','endorsements_pending','authority_pending','screening_pending')),
 package jsonb not null check(jsonb_typeof(package)='object'),
 created_at timestamptz not null default now(), submitted_at timestamptz
);
create table nimena_v2.honorary_nominators (
 nomination_id uuid not null references nimena_v2.honorary_intake(id),
 person_id uuid not null references nimena_v2.directory(person_id),
 version integer not null check(version>0),
 endorsed_at timestamptz, attestation jsonb,
 primary key(nomination_id,person_id,version)
);
alter table nimena_v2.honorary_intake enable row level security;
alter table nimena_v2.honorary_nominators enable row level security;
revoke all on nimena_v2.honorary_intake,nimena_v2.honorary_nominators from public,anon,authenticated;
create function nimena_v2.honorary_eligible(p_person uuid,p_available boolean) returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from nimena_v2.directory d join auth.users u on u.id=d.user_id join nimena_v2.test_access t on t.user_id=d.user_id and t.enabled
 where d.person_id=p_person and (not p_available or d.available) and d.financial_valid_until>now() and d.fellowship_source in ('NIMENA','NSE') and d.fellowship_verified_until>now()
 and length(btrim(d.verification_reference))>0 and length(btrim(d.membership_number))>0
 and u.email_confirmed_at is not null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now()) and exists(select 1 from public.user_roles r where r.user_id=d.user_id and r.role='member' and r.revoked_at is null));
$$;
revoke all on function nimena_v2.honorary_eligible(uuid,boolean) from public,anon,authenticated;
create function nimena_v2.honorary_workspace() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); me uuid; staff boolean; result jsonb;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'MFA required';end if;
 select person_id into me from nimena_v2.directory where user_id=actor and nimena_v2.honorary_eligible(person_id,false);
 staff:=exists(select 1 from nimena_v2.appointments where user_id=actor and office='secretariat' and revoked_at is null and starts_at<=now() and (ends_at is null or ends_at>now()));
 return jsonb_build_object('can_fellow',me is not null,'can_council',staff,'eligible',case when me is not null then coalesce((select jsonb_agg(jsonb_build_object('id',d.person_id,'name',d.display_name,'number',d.membership_number,'source',d.fellowship_source) order by d.display_name) from nimena_v2.directory d where d.person_id<>me and nimena_v2.honorary_eligible(d.person_id,true)),'[]'::jsonb) else '[]'::jsonb end,
 'records',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select h.id,h.reference,h.pathway,h.version,h.stage,h.package,h.created_at,h.submitted_at,h.initiator_id=actor as owned,
 exists(select 1 from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and n.person_id=me and n.endorsed_at is null) as can_endorse,
 coalesce((select jsonb_agg(jsonb_build_object('name',d.display_name,'endorsed',n.endorsed_at is not null,'eligible',nimena_v2.honorary_eligible(n.person_id,false)) order by d.display_name) from nimena_v2.honorary_nominators n join nimena_v2.directory d on d.person_id=n.person_id where n.nomination_id=h.id and n.version=h.version),'[]'::jsonb) as nominators
 from nimena_v2.honorary_intake h where (h.initiator_id=actor and (me is not null or staff)) or (h.submitted_at is not null and ((me is not null and exists(select 1 from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and n.person_id=me)) or staff))
 order by h.created_at desc limit 100) x),'[]'::jsonb));
end $$;
create function nimena_v2.honorary_action(p_action text,p_id uuid,p_version integer,p_pathway text,p_package jsonb,p_person uuid,p_attestation jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); me uuid; staff boolean; h nimena_v2.honorary_intake%rowtype; k text; clean jsonb:='{}'::jsonb; v text;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' then raise exception 'MFA required';end if;
 select person_id into me from nimena_v2.directory where user_id=actor and nimena_v2.honorary_eligible(person_id,false);
 staff:=exists(select 1 from nimena_v2.appointments where user_id=actor and office='secretariat' and revoked_at is null and starts_at<=now() and (ends_at is null or ends_at>now()));
 if p_action in ('create','save') then
 if p_action='save' then
  select * into h from nimena_v2.honorary_intake where id=p_id for update;
  if not found or h.initiator_id<>actor or h.stage<>'draft' or h.version<>p_version then raise exception 'Current owned draft required';end if;
  p_pathway:=h.pathway;
 end if;
 if not coalesce((p_pathway='fellow_led' and me is not null) or (p_pathway='council_led' and staff),false) then raise exception 'Eligible nominator or appointed Secretariat required';end if;
 if jsonb_typeof(p_package) is distinct from 'object' or octet_length(p_package::text)>45000 then raise exception 'Invalid nomination package';end if;
 foreach k in array array['nominee_name','nominee_profile','nomination_letter','nimena_contribution','maritime_contribution','evidence_references','motion_text','motion_reference','motion_date'] loop
  v:=btrim(coalesce(p_package->>k,''));if length(v)>8000 then raise exception 'Field too long';end if;
  if p_pathway='fellow_led' and k in ('motion_text','motion_reference','motion_date') then continue;end if;
  clean:=clean||jsonb_build_object(k,v);
 end loop;
 if length(clean->>'nominee_name') not between 3 and 300 then raise exception 'Nominee name required';end if;
 if p_action='create' then
 insert into nimena_v2.honorary_intake(initiator_id,pathway,package) values(actor,p_pathway,clean) returning * into h;
 if p_pathway='fellow_led' then insert into nimena_v2.honorary_nominators(nomination_id,person_id,version) values(h.id,me,h.version);end if;
 else update nimena_v2.honorary_intake set package=clean where id=h.id;end if;
 return h.id;
 end if;
 select * into h from nimena_v2.honorary_intake where id=p_id for update;
 if not found or h.version<>p_version then raise exception 'Current nomination version required';end if;
 if p_action='invite' then
 if h.initiator_id<>actor or me is null or h.pathway<>'fellow_led' or h.stage<>'draft' or p_person=me or not nimena_v2.honorary_eligible(p_person,true) then raise exception 'Eligible distinct opt-in Fellow required';end if;
 if (select count(*) from nimena_v2.honorary_nominators where nomination_id=h.id and version=h.version)>=10 then raise exception 'Maximum ten nominators for controlled intake';end if;
 insert into nimena_v2.honorary_nominators(nomination_id,person_id,version) values(h.id,p_person,h.version) on conflict do nothing;
 elsif p_action='submit' then
 if h.initiator_id<>actor or h.stage<>'draft' or not coalesce((h.pathway='fellow_led' and me is not null) or (h.pathway='council_led' and staff),false) then raise exception 'Authorized owned draft required';end if;
 foreach k in array array['nominee_name','nominee_profile','nomination_letter','nimena_contribution','maritime_contribution','evidence_references'] loop
 if length(btrim(coalesce(h.package->>k,'')))<3 then raise exception 'Complete nomination package required';end if;end loop;
 if h.pathway='fellow_led' then
 if (select count(*) from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and nimena_v2.honorary_eligible(n.person_id,false))<2 then raise exception 'At least two current eligible nominators required';end if;
 update nimena_v2.honorary_intake set stage='endorsements_pending',submitted_at=now() where id=h.id;
 else
 foreach k in array array['motion_text','motion_reference','motion_date'] loop if length(btrim(coalesce(h.package->>k,'')))<3 then raise exception 'Council motion record required';end if;end loop;
 if (h.package->>'motion_date') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or (h.package->>'motion_date')::date>current_date then raise exception 'Valid meeting date required';end if;
 update nimena_v2.honorary_intake set stage='authority_pending',submitted_at=now() where id=h.id;
 end if;
 elsif p_action='endorse' then
 if me is null or h.pathway<>'fellow_led' or h.stage not in ('endorsements_pending','screening_pending') or not coalesce(p_attestation @> '{"reviewed_version":true,"conflict_free":true,"not_nominee":true,"supports":true}'::jsonb,false) or length(btrim(coalesce(p_attestation->>'relationship',''))) not between 3 and 2000 or length(btrim(coalesce(p_attestation->>'basis',''))) not between 3 and 2000 then raise exception 'Current assigned eligible nominator and attestation required';end if;
 update nimena_v2.honorary_nominators set endorsed_at=now(),attestation=jsonb_build_object('reviewed_version',true,'conflict_free',true,'not_nominee',true,'supports',true,'relationship',btrim(p_attestation->>'relationship'),'basis',btrim(p_attestation->>'basis')) where nomination_id=h.id and person_id=me and version=h.version and endorsed_at is null;
 if not found then raise exception 'Assigned unendorsed nomination required';end if;
 if (select count(*) from nimena_v2.honorary_nominators n where n.nomination_id=h.id and n.version=h.version and n.endorsed_at is not null and nimena_v2.honorary_eligible(n.person_id,false))>=2 then update nimena_v2.honorary_intake set stage='screening_pending' where id=h.id;end if;
 else raise exception 'Unsupported nomination operation';end if;
 insert into nimena_v2.operations_audit(actor_id,action,details) values(actor,'honorary_'||p_action,jsonb_build_object('nomination_id',h.id,'version',h.version,'test_only',true));
 return h.id;
end $$;
create function public.v2_honorary_workspace() returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.honorary_workspace() $$;
create function public.v2_honorary_action(p_action text,p_id uuid,p_version integer,p_pathway text,p_package jsonb,p_person uuid,p_attestation jsonb) returns uuid language sql security invoker set search_path='' as $$ select nimena_v2.honorary_action(p_action,p_id,p_version,p_pathway,p_package,p_person,p_attestation) $$;
revoke all on function nimena_v2.honorary_workspace(),public.v2_honorary_workspace(),nimena_v2.honorary_action(text,uuid,integer,text,jsonb,uuid,jsonb),public.v2_honorary_action(text,uuid,integer,text,jsonb,uuid,jsonb) from public,anon,authenticated;
grant execute on function nimena_v2.honorary_workspace(),public.v2_honorary_workspace(),nimena_v2.honorary_action(text,uuid,integer,text,jsonb,uuid,jsonb),public.v2_honorary_action(text,uuid,integer,text,jsonb,uuid,jsonb) to authenticated;
notify pgrst,'reload schema';
