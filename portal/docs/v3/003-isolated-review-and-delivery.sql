-- Phase 3, isolated database only. Never activate production charging.
create table nimena_v3_config.reviewer_offices(user_id uuid primary key references auth.users(id),body text not null check(body in ('committee','board')),enabled boolean not null default false);
create table nimena_v3_config.evidence_items(id uuid primary key default gen_random_uuid(),case_id uuid not null,case_revision int not null,criterion text not null,metadata jsonb not null,created_by uuid not null references auth.users(id),created_at timestamptz not null default now(),foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create table nimena_v3_config.evidence_findings(id uuid primary key default gen_random_uuid(),evidence_id uuid not null references nimena_v3_config.evidence_items(id),reviewer_id uuid not null references auth.users(id),status text not null check(status in ('verification_pending','verified_accepted','clarification_required','rejected','superseded')),details jsonb not null,recorded_at timestamptz not null default now());
create table nimena_v3_config.professional_findings(id uuid primary key default gen_random_uuid(),case_id uuid not null,case_revision int not null,criterion text not null,evidence_id uuid not null references nimena_v3_config.evidence_items(id),verification_id uuid references nimena_v3_config.evidence_findings(id),finding text not null check(finding in ('M','N','P','NA')),method text not null,reason text not null,reviewer_id uuid not null references auth.users(id),recorded_at timestamptz not null default now(),foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create table nimena_v3_config.competence_domains(code text primary key,label text not null);
insert into nimena_v3_config.competence_domains values ('D1','Engineering knowledge and systems'),('D2','Operation, maintenance, diagnostics and reliability'),('D3','Safety, risk, emergency response, environment and regulatory compliance'),('D4','Planning, records, resources, costs and maintenance management'),('D5','Communication, leadership, supervision and personnel development'),('D6','Ethics, CPD and accountability');
create table nimena_v3_config.portfolio_examples(id uuid primary key default gen_random_uuid(),case_id uuid not null,case_revision int not null,content jsonb not null,created_by uuid not null references auth.users(id),created_at timestamptz not null default now(),foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision));
create table nimena_v3_config.invitation_delivery(request_id uuid primary key references nimena_v3_config.benefactor_requests(id),state text not null default 'queued' check(state in ('queued','sending','provider_accepted','delivery_unknown')),provider_id text,updated_at timestamptz not null default now());
do $$declare t text;begin foreach t in array array['reviewer_offices','evidence_items','evidence_findings','professional_findings','competence_domains','portfolio_examples','invitation_delivery'] loop execute format('alter table nimena_v3_config.%I enable row level security',t);end loop;end$$;
revoke all on all tables in schema nimena_v3_config from public,anon,authenticated,service_role;
create function nimena_v3_config.queue_benefactor() returns trigger language plpgsql set search_path='' as $$begin insert into nimena_v3_config.invitation_delivery(request_id) values(new.id);return new;end$$;
create trigger v3_benefactor_queue after insert on nimena_v3_config.benefactor_requests for each row execute function nimena_v3_config.queue_benefactor();
create function nimena_v3_config.mail_claim(p_id uuid,p_allow text[]) returns jsonb language plpgsql security definer set search_path='' as $$
declare q record;begin
 select b.id,b.payer_email,b.purpose,b.limit_kobo,b.expires_at into q from nimena_v3_config.benefactor_requests b join nimena_v3_config.intake_cases c on c.id=b.case_id and c.revision=b.case_revision join auth.users u on lower(u.email)=b.payer_email and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false) and (u.banned_until is null or u.banned_until<now()) join nimena_v3_config.actors a on a.user_id=u.id and a.role='benefactor' and a.enabled where b.id=p_id and b.state='pending' and b.expires_at>now() and b.payer_email=any(p_allow);
 if not found then return null;end if;
 update nimena_v3_config.invitation_delivery set state='sending',updated_at=now() where request_id=p_id and state='queued';if not found then return null;end if;return to_jsonb(q);
end$$;
create function nimena_v3_config.mail_finish(p_id uuid,p_provider_id text) returns boolean language plpgsql security definer set search_path='' as $$begin update nimena_v3_config.invitation_delivery set state=case when coalesce(p_provider_id,'')<>'' then 'provider_accepted' else 'delivery_unknown' end,provider_id=nullif(left(p_provider_id,200),''),updated_at=now() where request_id=p_id and state='sending';return found;end$$;
create function public.v3_mail_claim(p_id uuid,p_allow text[]) returns jsonb language sql security invoker set search_path='' as $$select nimena_v3_config.mail_claim(p_id,p_allow)$$;
create function public.v3_mail_finish(p_id uuid,p_provider_id text) returns boolean language sql security invoker set search_path='' as $$select nimena_v3_config.mail_finish(p_id,p_provider_id)$$;
revoke all on function public.v3_mail_claim(uuid,text[]),public.v3_mail_finish(uuid,text),nimena_v3_config.mail_claim(uuid,text[]),nimena_v3_config.mail_finish(uuid,text),nimena_v3_config.queue_benefactor() from public,anon,authenticated;
grant usage on schema nimena_v3_config to service_role;
grant execute on function public.v3_mail_claim(uuid,text[]),public.v3_mail_finish(uuid,text),nimena_v3_config.mail_claim(uuid,text[]),nimena_v3_config.mail_finish(uuid,text) to service_role;
create function nimena_v3_config.phase3(op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); ar text; c nimena_v3_config.intake_cases%rowtype; e nimena_v3_config.evidence_items%rowtype; v nimena_v3_config.evidence_findings%rowtype; r jsonb; cid uuid; rid uuid; own boolean; assigned boolean; mandatory boolean; k text; body_name text; details jsonb;
begin
 select a.role into ar from nimena_v3_config.actors a join auth.users au on au.id=a.user_id where a.user_id=u and a.enabled and au.email_confirmed_at is not null and not coalesce(au.is_anonymous,false) and (au.banned_until is null or au.banned_until<now());
 if ar is null then raise exception 'Isolated actor required' using errcode='42501';end if;
 if op='catalog' then
 r:=nimena_v3_config.dispatch(op,p);
 if ar='reviewer' then r:=jsonb_set(r,'{cases}',coalesce((select jsonb_agg(x) from jsonb_array_elements(r->'cases') x join nimena_v3_config.form_profiles f on f.rule_version=x->>'rule_version' and f.grade=x->>'grade' join nimena_v3_config.reviewer_offices o on o.user_id=u and o.enabled and o.body=f.review_body),'[]'::jsonb));end if;
 return r;
 end if;
 if op in ('create','respond') then return nimena_v3_config.dispatch(op,p);end if;
 cid:=(p->>'case_id')::uuid;
 select * into c from nimena_v3_config.intake_cases where id=cid for update;
 if not found then raise exception 'Case unavailable';end if;
 select review_body into body_name from nimena_v3_config.form_profiles where rule_version=c.rule_version and grade=c.grade;
 own:=c.owner_id=u;
 assigned:=ar='reviewer' and auth.jwt()->>'aal'='aal2' and exists(select 1 from nimena_v3_config.reviewer_assignments a join nimena_v3_config.reviewer_offices o on o.user_id=a.reviewer_id and o.enabled and o.body=body_name where a.case_id=cid and a.reviewer_id=u and a.enabled);
 if not(own or coalesce(assigned,false)) then raise exception 'Case unavailable' using errcode='42501';end if;
 if op='detail' then
 r:=nimena_v3_config.dispatch(op,p);
 return r||jsonb_build_object('evidence',(select coalesce(jsonb_agg(to_jsonb(i)||jsonb_build_object('findings',(select coalesce(jsonb_agg(to_jsonb(f) order by f.recorded_at desc,f.id),'[]'::jsonb) from nimena_v3_config.evidence_findings f where f.evidence_id=i.id)) order by i.created_at desc),'[]'::jsonb) from nimena_v3_config.evidence_items i where i.case_id=cid),'professional',(select coalesce(jsonb_agg(to_jsonb(f) order by f.recorded_at desc,f.id),'[]'::jsonb) from nimena_v3_config.professional_findings f where f.case_id=cid),'domains',(select jsonb_agg(to_jsonb(d) order by d.code) from nimena_v3_config.competence_domains d),'portfolio',(select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from nimena_v3_config.portfolio_examples x where x.case_id=cid),'tariffs',(select jsonb_agg(to_jsonb(t) order by t.charge_code) from nimena_v3_config.monetary_catalogue t where t.rule_version=c.rule_version and (t.basis=c.grade and (t.charge_code like 'A%' or t.charge_code like 'B%') or (c.grade='corporate' and t.basis in ('graduate_to_corporate','associate_to_corporate','retired_corporate','overseas_corporate')) or (c.grade='fellow' and t.basis in ('corporate_to_fellow','retired_fellow','overseas_fellow')))),'delivery',case when own then (select coalesce(jsonb_agg(to_jsonb(m)),'[]'::jsonb) from nimena_v3_config.invitation_delivery m join nimena_v3_config.benefactor_requests b on b.id=m.request_id where b.case_id=cid) else '[]'::jsonb end);
 end if;
 if (p->>'revision')::int is distinct from c.revision then raise exception 'Stale revision';end if;
 if op='evidence_add' then
 if not own or ar not in ('applicant','nominator') or c.state<>'test_ready' then raise exception 'Lock test intake first';end if;
 if not exists(select 1 from nimena_v3_config.route_fields f where f.rule_version=c.rule_version and f.route_code=c.route_code and f.field_key=p->>'criterion') then raise exception 'Invalid criterion';end if;
 foreach k in array array['reference','issuer','source_dates','provenance','related_record','original_filename','classification'] loop if coalesce(btrim(p->>k),'')='' or length(p->>k)>4000 then raise exception 'Missing evidence metadata';end if;end loop;
 if p->>'classification' not in ('restricted','confidential') then raise exception 'Classification';end if;
 details:=jsonb_build_object('reference',p->>'reference','issuer',p->>'issuer','source_dates',p->>'source_dates','provenance',p->>'provenance','related_record',p->>'related_record','original_filename',p->>'original_filename','classification',p->>'classification');
 insert into nimena_v3_config.evidence_items(case_id,case_revision,criterion,metadata,created_by) values(cid,c.revision,p->>'criterion',details,u) returning id into rid;
 elsif op='portfolio_add' then
 if not own or c.state<>'test_ready' or c.grade not in ('corporate','fellow') then raise exception 'Portfolio unavailable';end if;
 details:='{}';
 foreach k in array array['context','own_role','issue','options','judgement','outcome','safety_ethics','learning','evidence','domains'] loop if coalesce(btrim(p->>k),'')='' or length(p->>k)>4000 then raise exception 'Missing portfolio field';end if;details:=details||jsonb_build_object(k,p->>k);end loop;
 insert into nimena_v3_config.portfolio_examples(case_id,case_revision,content,created_by) values(cid,c.revision,details,u) returning id into rid;
 elsif op in ('evidence_review','professional_finding') then
 if not coalesce(assigned,false) or own or c.state<>'test_ready' or p->>'conflict_free' is distinct from 'yes' then raise exception 'Independent assigned reviewer MFA required';end if;
 select * into e from nimena_v3_config.evidence_items where id=(p->>'evidence_id')::uuid and case_id=cid and case_revision=c.revision;
 if not found then raise exception 'Evidence does not match this revision';end if;
 foreach k in array array['method','reason'] loop if coalesce(btrim(p->>k),'')='' or length(p->>k)>4000 then raise exception 'Method and reason required';end if;end loop;
 if op='evidence_review' then
 details:=jsonb_build_object('method',p->>'method','reason',p->>'reason');
 foreach k in array array['authenticity','validity','level_relevance','acceptance'] loop if coalesce(btrim(p->>k),'')='' or length(p->>k)>4000 then raise exception 'Separate evidence findings required';end if;details:=details||jsonb_build_object(k,p->>k);end loop;
 insert into nimena_v3_config.evidence_findings(evidence_id,reviewer_id,status,details) values(e.id,u,p->>'status',details) returning id into rid;
 else
 select f.required into mandatory from nimena_v3_config.route_fields f where f.rule_version=c.rule_version and f.route_code=c.route_code and f.field_key=p->>'criterion';
 if not found then if c.grade<>'corporate' or not exists(select 1 from nimena_v3_config.competence_domains where code=p->>'criterion') then raise exception 'Invalid criterion';end if;mandatory:=c.route_code='CM3';
 elsif e.criterion<>p->>'criterion' then raise exception 'Evidence criterion mismatch';end if;
 if p->>'finding'='NA' and (mandatory or (c.route_code='GM2' and p->>'criterion' in ('training','service'))) then raise exception 'Mandatory or alternative criterion cannot be hidden';end if;
 select * into v from nimena_v3_config.evidence_findings where evidence_id=e.id order by recorded_at desc,id desc limit 1;
 if p->>'finding'='M' and (v.id is null or v.status<>'verified_accepted') then raise exception 'Accepted evidence required for Met';end if;
 insert into nimena_v3_config.professional_findings(case_id,case_revision,criterion,evidence_id,verification_id,finding,method,reason,reviewer_id) values(cid,c.revision,p->>'criterion',e.id,v.id,p->>'finding',p->>'method',p->>'reason',u) returning id into rid;
 end if;
 else return nimena_v3_config.dispatch(op,p);end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,rid);return jsonb_build_object('id',rid,'case',to_jsonb(c));
end$$;
revoke all on function nimena_v3_config.phase3(text,jsonb),nimena_v3_config.dispatch(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function nimena_v3_config.phase3(text,jsonb) to authenticated;
create or replace function public.v3_isolated_workspace(op text,p jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select nimena_v3_config.phase3(op,p)$$;
