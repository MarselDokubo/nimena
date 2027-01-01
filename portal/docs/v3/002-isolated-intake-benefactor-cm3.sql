-- Phase 2, isolated development ONLY. Apply 001 first. No writes to nimena_v2.
-- No live submission, payment, membership, endorsement or institutional decision.
create table nimena_v3_config.route_fields(
 rule_version text not null references nimena_v3_config.rule_baselines(version),route_code text not null,
 field_key text not null, label text not null, required boolean not null, position integer not null,
 primary key(rule_version,route_code,field_key)
);
insert into nimena_v3_config.route_fields values
('AGM-2026-12-12-v1','ST1','programme','Programme title',true,1),
('AGM-2026-12-12-v1','ST1','institution','Institution/provider',true,2),
('AGM-2026-12-12-v1','ST1','level','Programme level',true,3),
('AGM-2026-12-12-v1','ST1','status','Current enrolment status',true,4),
('AGM-2026-12-12-v1','ST1','dates','Start and expected completion dates',true,5),
('AGM-2026-12-12-v1','ST1','enrolment','Enrolment/status evidence reference',true,6),
('AGM-2026-12-12-v1','ST2','programme','Training/cadetship title',true,1),
('AGM-2026-12-12-v1','ST2','institution','Training provider',true,2),
('AGM-2026-12-12-v1','ST2','level','Training level',true,3),
('AGM-2026-12-12-v1','ST2','status','Current training status',true,4),
('AGM-2026-12-12-v1','ST2','dates','Start and expected completion dates',true,5),
('AGM-2026-12-12-v1','ST2','training','Training confirmation reference',true,6),
('AGM-2026-12-12-v1','ST3','organisation','Placement organisation',true,1),
('AGM-2026-12-12-v1','ST3','dates','Placement dates',true,2),
('AGM-2026-12-12-v1','ST3','duties','Actual duties',true,3),
('AGM-2026-12-12-v1','ST3','supervisor','Supervisor',true,4),
('AGM-2026-12-12-v1','ST3','placement','Placement/attachment confirmation reference',true,5),
('AGM-2026-12-12-v1','GM1','award','Award and level',true,1),
('AGM-2026-12-12-v1','GM1','discipline','Discipline',true,2),
('AGM-2026-12-12-v1','GM1','institution','Institution',true,3),
('AGM-2026-12-12-v1','GM1','completion','Completion date',true,4),
('AGM-2026-12-12-v1','GM1','development','Employment/development status',true,5),
('AGM-2026-12-12-v1','GM1','qualification','Qualification evidence reference',true,6),
('AGM-2026-12-12-v1','GM2','coc','Engineering watchkeeper CoC/equivalent',true,1),
('AGM-2026-12-12-v1','GM2','issuer','Issuing authority',true,2),
('AGM-2026-12-12-v1','GM2','validity','Issue and validity details',true,3),
('AGM-2026-12-12-v1','GM2','anchor','Watchkeeper qualification date',true,4),
('AGM-2026-12-12-v1','GM2','coc_evidence','CoC evidence reference',true,5),
('AGM-2026-12-12-v1','GM2','training','Approved cadetship/workshop evidence reference',false,6),
('AGM-2026-12-12-v1','GM2','service','Verified relevant service evidence reference and periods',false,7),
('AGM-2026-12-12-v1','GM2','duties','Role and supervision',true,8),
('AGM-2026-12-12-v1','GM3','award','Technical/vocational award',true,1),
('AGM-2026-12-12-v1','GM3','institution','Institution and level',true,2),
('AGM-2026-12-12-v1','GM3','completion','Completion date',true,3),
('AGM-2026-12-12-v1','GM3','practice','Supervised practice periods',true,4),
('AGM-2026-12-12-v1','GM3','employer','Employer',true,5),
('AGM-2026-12-12-v1','GM3','duties','Actual duties',true,6),
('AGM-2026-12-12-v1','GM3','supervisor','Supervisor',true,7),
('AGM-2026-12-12-v1','GM3','qualification','Award evidence reference',true,8),
('AGM-2026-12-12-v1','GM3','practice_evidence','Practice and supervision evidence reference',true,9),
('AGM-2026-12-12-v1','AM1','award','Allied university degree and date',true,1),
('AGM-2026-12-12-v1','AM1','practice','Relevant practice periods',true,2),
('AGM-2026-12-12-v1','AM1','duties','Actual responsibilities',true,3),
('AGM-2026-12-12-v1','AM1','relevance','Maritime/offshore relevance',true,4),
('AGM-2026-12-12-v1','AM1','qualification','Qualification evidence reference',true,5),
('AGM-2026-12-12-v1','AM1','practice_evidence','Practice evidence reference',true,6),
('AGM-2026-12-12-v1','AM1','cpd','CPD and references',false,7),
('AGM-2026-12-12-v1','AM2','award','HND/equivalent technical qualification and date',true,1),
('AGM-2026-12-12-v1','AM2','practice','Relevant practice periods',true,2),
('AGM-2026-12-12-v1','AM2','duties','Actual responsibilities',true,3),
('AGM-2026-12-12-v1','AM2','relevance','Maritime/offshore relevance',true,4),
('AGM-2026-12-12-v1','AM2','qualification','Qualification evidence reference',true,5),
('AGM-2026-12-12-v1','AM2','practice_evidence','Practice evidence reference',true,6),
('AGM-2026-12-12-v1','AM2','cpd','CPD and references',false,7),
('AGM-2026-12-12-v1','AM3','equivalence','Equivalence narrative',true,1),
('AGM-2026-12-12-v1','AM3','practice','Experience periods and roles',true,2),
('AGM-2026-12-12-v1','AM3','projects','Technical outputs/projects',true,3),
('AGM-2026-12-12-v1','AM3','relevance','Maritime/offshore relevance',true,4),
('AGM-2026-12-12-v1','AM3','references','Substantiating evidence/reference',true,5),
('AGM-2026-12-12-v1','CM1','institution','Institution',true,1),
('AGM-2026-12-12-v1','CM1','designation','Exact competence-based grade',true,2),
('AGM-2026-12-12-v1','CM1','number','Membership number',true,3),
('AGM-2026-12-12-v1','CM1','standing','Admission and standing dates',true,4),
('AGM-2026-12-12-v1','CM1','engagement','Relevant engagement',true,5),
('AGM-2026-12-12-v1','CM1','retirement','Retirement/cessation details',false,6),
('AGM-2026-12-12-v1','CM1','standing_evidence','Standing and grade evidence reference',true,7),
('AGM-2026-12-12-v1','CM1','practice_evidence','Engagement evidence reference',true,8),
('AGM-2026-12-12-v1','CM1','ethics','Ethics and safety statement',true,9),
('AGM-2026-12-12-v1','CM1','cpd','Relevant CPD',true,10),
('AGM-2026-12-12-v1','CM1','sponsors','Two professional sponsor references (not confirmation)',true,11),
('AGM-2026-12-12-v1','CM2','award','Degree or accepted equivalent',true,1),
('AGM-2026-12-12-v1','CM2','completion','Completion date',true,2),
('AGM-2026-12-12-v1','CM2','practice','Responsible post-qualification practice periods',true,3),
('AGM-2026-12-12-v1','CM2','study','Full-time study periods (or none)',true,4),
('AGM-2026-12-12-v1','CM2','credit','Postgraduate credit and approval basis',false,5),
('AGM-2026-12-12-v1','CM2','qualification','Qualification evidence reference',true,6),
('AGM-2026-12-12-v1','CM2','practice_evidence','Responsibility evidence reference',true,7),
('AGM-2026-12-12-v1','CM2','ethics','Ethics and safety statement',true,8),
('AGM-2026-12-12-v1','CM2','cpd','Relevant CPD',true,9),
('AGM-2026-12-12-v1','CM2','sponsors','Two professional sponsor references (not confirmation)',true,10),
('AGM-2026-12-12-v1','CM3','coc','Senior engineering CoC',true,1),
('AGM-2026-12-12-v1','CM3','issuer','Issuing authority, dates and validity',true,2),
('AGM-2026-12-12-v1','CM3','anchor','Watchkeeper qualification date',true,3),
('AGM-2026-12-12-v1','CM3','service','Sea and shore service periods, assets and actual duties',true,4),
('AGM-2026-12-12-v1','CM3','safety','Safety/ancillary training',true,5),
('AGM-2026-12-12-v1','CM3','portfolio','Competence portfolio reference',true,6),
('AGM-2026-12-12-v1','CM3','coc_evidence','CoC evidence reference',true,7),
('AGM-2026-12-12-v1','CM3','service_evidence','Service evidence references',true,8),
('AGM-2026-12-12-v1','CM3','training_evidence','Training evidence references',true,9),
('AGM-2026-12-12-v1','CM3','ethics','Ethics and safety statement',true,10),
('AGM-2026-12-12-v1','CM3','cpd','Relevant CPD',true,11),
('AGM-2026-12-12-v1','CM3','sponsors','Two professional sponsor references (not confirmation)',true,12),
('AGM-2026-12-12-v1','CM4','award','Academic/professional/technical qualification',true,1),
('AGM-2026-12-12-v1','CM4','practice','Responsible practice periods',true,2),
('AGM-2026-12-12-v1','CM4','duties','Progressive duties and accountability',true,3),
('AGM-2026-12-12-v1','CM4','relevance','Marine/offshore relevance',true,4),
('AGM-2026-12-12-v1','CM4','projects','Projects and technical outputs',true,5),
('AGM-2026-12-12-v1','CM4','learning','Additional learning and registration',false,6),
('AGM-2026-12-12-v1','CM4','qualification','Qualification evidence reference',true,7),
('AGM-2026-12-12-v1','CM4','practice_evidence','Practice evidence reference',true,8),
('AGM-2026-12-12-v1','CM4','ethics','Ethics and safety statement',true,9),
('AGM-2026-12-12-v1','CM4','cpd','Relevant CPD',true,10),
('AGM-2026-12-12-v1','CM4','sponsors','Two professional sponsor references (not confirmation)',true,11),
('AGM-2026-12-12-v1','CM5','institution','Recognised professional body',true,1),
('AGM-2026-12-12-v1','CM5','designation','Exact senior designation',true,2),
('AGM-2026-12-12-v1','CM5','registration','Registration identifier and standing',true,3),
('AGM-2026-12-12-v1','CM5','recognition','Recognition basis',true,4),
('AGM-2026-12-12-v1','CM5','practice','Relevant responsible practice',true,5),
('AGM-2026-12-12-v1','CM5','standing_evidence','Standing evidence reference',true,6),
('AGM-2026-12-12-v1','CM5','practice_evidence','Practice evidence reference',true,7),
('AGM-2026-12-12-v1','CM5','ethics','Ethics and safety statement',true,8),
('AGM-2026-12-12-v1','CM5','cpd','Relevant CPD',true,9),
('AGM-2026-12-12-v1','CM5','sponsors','Two professional sponsor references (not confirmation)',true,10),
('AGM-2026-12-12-v1','F1','member_number','Existing membership number',true,1),
('AGM-2026-12-12-v1','F1','history','Corporate membership continuity and standing',true,2),
('AGM-2026-12-12-v1','F1','experience','Cumulative post-qualification experience',true,3),
('AGM-2026-12-12-v1','F1','qualifications','Qualifications and detailed CV reference',true,4),
('AGM-2026-12-12-v1','F1','leadership','Leadership and achievements',true,5),
('AGM-2026-12-12-v1','F1','publications','Publication citations and evidence',true,6),
('AGM-2026-12-12-v1','F1','agm','AGM attendance evidence',true,7),
('AGM-2026-12-12-v1','F1','contribution','Institutional service, mentorship and impact',true,8),
('AGM-2026-12-12-v1','F1','standing_evidence','Membership/standing evidence reference',true,9),
('AGM-2026-12-12-v1','F1','experience_evidence','Experience evidence reference',true,10),
('AGM-2026-12-12-v1','F1','endorsements','Professional endorsement references (not confirmation)',true,11),
('AGM-2026-12-12-v1','individual','nominee','Nominee identity and authorised contact',true,1),
('AGM-2026-12-12-v1','individual','nonmembership','Non-membership verification reference',true,2),
('AGM-2026-12-12-v1','individual','nominators','Eligible nominator identities and standing references',true,3),
('AGM-2026-12-12-v1','individual','grounds','Nomination grounds and exceptional contributions',true,4),
('AGM-2026-12-12-v1','individual','integrity','Integrity/standing evidence reference',true,5),
('AGM-2026-12-12-v1','individual','evidence','Written nomination, profile and contribution evidence',true,6),
('AGM-2026-12-12-v1','individual','endorsements','Authenticated endorsement references',true,7),
('AGM-2026-12-12-v1','council','nominee','Nominee identity and authorised contact',true,1),
('AGM-2026-12-12-v1','council','nonmembership','Non-membership verification reference',true,2),
('AGM-2026-12-12-v1','council','motion','Council motion and date',true,3),
('AGM-2026-12-12-v1','council','resolution','Meeting/minute/resolution reference',true,4),
('AGM-2026-12-12-v1','council','grounds','Exceptional contributions and nomination grounds',true,5),
('AGM-2026-12-12-v1','council','integrity','Integrity/standing evidence reference',true,6),
('AGM-2026-12-12-v1','council','evidence','Formal collective motion and contribution evidence',true,7);
-- Operators provision isolated actors/assignments explicitly; never copy production roles.
create table nimena_v3_config.actors(
 user_id uuid primary key references auth.users(id), role text not null check(role in ('applicant','nominator','reviewer','benefactor')), enabled boolean not null default false
);
create table nimena_v3_config.intake_cases(
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id),
 rule_version text not null, grade text not null, route_code text not null, form_code text not null, form_version integer not null,
 revision integer not null default 1, payload jsonb not null default '{}'::jsonb, state text not null default 'draft' check(state in ('draft','test_ready')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 foreign key(rule_version,grade,route_code) references nimena_v3_config.route_profiles(rule_version,grade,route_code),
 foreign key(rule_version,form_code,form_version) references nimena_v3_config.form_profiles(rule_version,form_code,form_version)
);
create table nimena_v3_config.intake_snapshots(
 case_id uuid not null references nimena_v3_config.intake_cases(id),revision integer not null,
 content jsonb not null, saved_at timestamptz not null default now(), primary key(case_id,revision)
);
create table nimena_v3_config.reviewer_assignments(
 case_id uuid not null references nimena_v3_config.intake_cases(id),reviewer_id uuid not null references auth.users(id), enabled boolean not null default false, primary key(case_id,reviewer_id)
);
create table nimena_v3_config.benefactor_requests(
 id uuid primary key default gen_random_uuid(),case_id uuid not null references nimena_v3_config.intake_cases(id),
 case_revision integer not null, payer_email text not null, purpose text not null check(purpose in ('application','admission','subscription')),
 limit_kobo bigint not null check(limit_kobo between 1 and 10000000000), expires_at timestamptz not null,
 state text not null default 'pending' check(state in ('pending','confirmed','declined','revoked')),
 confirmed_by uuid references auth.users(id), responded_at timestamptz, created_at timestamptz not null default now(),
 foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision)
);
create unique index v3_one_pending_benefactor on nimena_v3_config.benefactor_requests(case_id,case_revision,purpose) where state in ('pending','confirmed');
create table nimena_v3_config.cm3_reports(
 id uuid primary key default gen_random_uuid(),case_id uuid not null references nimena_v3_config.intake_cases(id),case_revision integer not null,
 reviewer_id uuid not null references auth.users(id), report jsonb not null, calculation jsonb not null,
 recorded_at timestamptz not null default now(),
 foreign key(case_id,case_revision) references nimena_v3_config.intake_snapshots(case_id,revision)
);
create table nimena_v3_config.audit(
 id bigint generated always as identity primary key, actor_id uuid not null, action text not null, object_id uuid not null, recorded_at timestamptz not null default now()
);
do $$ declare t text; begin
 foreach t in array array['route_fields','actors','intake_cases','intake_snapshots','reviewer_assignments','benefactor_requests','cm3_reports','audit'] loop
 execute format('alter table nimena_v3_config.%I enable row level security',t);
 end loop;
end $$;
revoke all on all tables in schema nimena_v3_config from public,anon,authenticated,service_role;
-- Input validation is completeness only. Evidence references are claims, not verification.
create function nimena_v3_config.validate_intake(p_route text,p_payload jsonb,p_complete boolean)
returns text[] language plpgsql stable set search_path='' as $$
declare errors text[]:='{}'; k text; f record;
begin
 if p_payload is null or jsonb_typeof(p_payload)<>'object' or octet_length(p_payload::text)>100000 then return array['Invalid payload']; end if;
 if not exists(select 1 from nimena_v3_config.route_fields where rule_version='AGM-2026-12-12-v1' and route_code=p_route) then return array['Unknown route']; end if;
 for k in select jsonb_object_keys(p_payload) loop
 if k not in ('name','contact','declaration') and not exists(select 1 from nimena_v3_config.route_fields where rule_version='AGM-2026-12-12-v1' and route_code=p_route and field_key=k) then errors:=array_append(errors,'Unexpected field: '||k);
 elsif jsonb_typeof(p_payload->k)<>'string' or length(p_payload->>k)>8000 then errors:=array_append(errors,'Invalid field: '||k); end if;
 end loop;
 if p_complete then
 for f in select field_key,label from nimena_v3_config.route_fields where rule_version='AGM-2026-12-12-v1' and route_code=p_route and required loop
 if coalesce(btrim(p_payload->>f.field_key),'')='' then errors:=array_append(errors,'Missing: '||f.label); end if;
 end loop;
 if coalesce(btrim(p_payload->>'name'),'')='' or coalesce(btrim(p_payload->>'contact'),'')='' then errors:=array_append(errors,'Name and contact required'); end if;
 if p_payload->>'declaration' is distinct from 'accepted' then errors:=array_append(errors,'Declaration required'); end if;
 if p_route='GM2' and coalesce(btrim(p_payload->>'training'),'')='' and coalesce(btrim(p_payload->>'service'),'')='' then errors:=array_append(errors,'Training and/or service evidence required'); end if;
 end if;
 return errors;
end $$;
-- Exact numeric aggregation, with no date-to-month conversion or favourable rounding.
-- Inclusive interval check is a conservative engineering safeguard pending accepted boundary convention.
-- No rows = PENDING; incomplete/invalid rows cannot produce a saved report.
create function nimena_v3_config.cm3_calculate(p_report jsonb)
returns jsonb language plpgsql stable set search_path='' as $$
declare a date; cutoff date; r jsonb; v jsonb; ss numeric:=0; rr numeric:=0; hh numeric:=0; e numeric; f numeric; b date; z date; sb date; sz date; idx integer:=0; j integer; seen daterange[]:='{}'; span daterange; n integer;
begin
 if p_report is null or jsonb_typeof(p_report)<>'object' or octet_length(p_report::text)>250000 or jsonb_typeof(p_report->'rows') is distinct from 'array' then raise exception 'Invalid report'; end if;
 n:=jsonb_array_length(p_report->'rows'); if n>200 then raise exception 'Too many periods; retain continuation separately'; end if;
 if n=0 then return jsonb_build_object('status','PENDING','sea',0,'responsible',0,'shore',0,'shore_credit',0,'total',0); end if;
 if coalesce(btrim(p_report->>'anchor_evidence'),'')='' or coalesce(btrim(p_report->>'method'),'')='' then raise exception 'Anchor evidence and month method required'; end if;
 a:=(p_report->>'anchor')::date; cutoff:=(p_report->>'cutoff')::date;
 if a is null or cutoff is null or a>cutoff or cutoff>current_date then raise exception 'Invalid anchor/cutoff'; end if;
 for r in select value from jsonb_array_elements(p_report->'rows') loop
 idx:=idx+1;
 if r->>'kind' not in ('Sea','Shore') or r->>'kind' is null then raise exception 'Invalid service kind at %',idx; end if;
 if jsonb_typeof(r->'eligible') is distinct from 'number' or jsonb_typeof(r->'senior') is distinct from 'number' then raise exception 'Numeric months required at %',idx; end if;
 e:=(r->>'eligible')::numeric; f:=(r->>'senior')::numeric;
 if e<0 or f<0 or f>e or (r->>'kind'='Shore' and f<>0) then raise exception 'Invalid month subset at %',idx; end if;
 sb:=(r->>'source_start')::date; sz:=(r->>'source_end')::date; b:=(r->>'start')::date; z:=(r->>'end')::date;
 if sb is null or sz is null or b is null or z is null or sb>sz or b<sb or z>sz or b>z or b<a or z>cutoff then raise exception 'Invalid eligible interval at %',idx; end if;
 if coalesce(btrim(r->>'asset'),'')='' or coalesce(btrim(r->>'role'),'')='' or coalesce(btrim(r->>'evidence'),'')='' or coalesce(btrim(r->>'working'),'')='' or coalesce(btrim(r->>'verification'),'')='' or r->>'verified' is distinct from 'yes' then raise exception 'Verified evidence, asset, duties and working required at %',idx; end if;
 if f>0 and coalesce(btrim(r->>'senior_working'),'')='' then raise exception 'Responsible subset working required'; end if;
 if r->>'kind'='Shore' and r->>'comparable' is distinct from 'yes' then raise exception 'Shore comparability required'; end if;
 span:=daterange(b,z,'[]');
 if exists(select 1 from unnest(seen) as u(x) where x && span) then raise exception 'Overlapping eligible intervals at %',idx; end if;
 seen:=array_append(seen,span);
 if r->>'kind'='Sea' then ss:=ss+e;rr:=rr+f;else hh:=hh+e;end if;
 end loop;
 return jsonb_build_object('sea',ss,'responsible',rr,'shore',hh,'shore_credit',least(hh,12),'shore_excluded',greatest(hh-12,0),'total',ss+least(hh,12),'status',case when ss>=24 and rr>=12 and rr<=ss and ss+least(hh,12)>=36 then 'TIME THRESHOLDS MET' else 'TIME THRESHOLDS NOT MET' end,'verification','reviewer recorded; independent review pending','admission_authorized',false);
end $$;
-- Single internal dispatcher; no caller-supplied identity or role.
create function nimena_v3_config.dispatch(op text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); role_name text; em text; c nimena_v3_config.intake_cases%rowtype; f nimena_v3_config.form_profiles%rowtype; req nimena_v3_config.benefactor_requests%rowtype; cid uuid; rid uuid; errors text[]; calc jsonb; answer jsonb; own boolean; assigned boolean; target_email text;
begin
 select a.role,lower(au.email) into role_name,em from nimena_v3_config.actors a join auth.users au on au.id=a.user_id where a.user_id=u and a.enabled and au.email_confirmed_at is not null and not coalesce(au.is_anonymous,false) and (au.banned_until is null or au.banned_until<now());
 if role_name is null then raise exception 'Isolated test actor required' using errcode='42501'; end if;
 if op='catalog' then
 return jsonb_build_object('role',role_name,'forms',(select jsonb_agg(to_jsonb(x) order by x.grade) from nimena_v3_config.form_profiles x where x.rule_version='AGM-2026-12-12-v1' and ((role_name='applicant' and entry_mode='applicant') or (role_name='nominator' and entry_mode='authorized_nomination'))),'routes',(select jsonb_agg(to_jsonb(x) order by x.route_code) from nimena_v3_config.route_profiles x where x.rule_version='AGM-2026-12-12-v1'),'fields',(select jsonb_agg(to_jsonb(x) order by x.position) from nimena_v3_config.route_fields x),'cases',(select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]'::jsonb) from (select id,grade,route_code,form_code,form_version,rule_version,revision,state,created_at from nimena_v3_config.intake_cases q where q.owner_id=u or (role_name='reviewer' and auth.jwt()->>'aal'='aal2' and exists(select 1 from nimena_v3_config.reviewer_assignments a where a.case_id=q.id and a.reviewer_id=u and a.enabled)) order by created_at desc limit 100)x),'invitations',(select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'case_id',b.case_id,'purpose',b.purpose,'limit_kobo',b.limit_kobo,'expires_at',b.expires_at,'state',b.state)),'[]'::jsonb) from nimena_v3_config.benefactor_requests b join nimena_v3_config.intake_cases q on q.id=b.case_id and q.revision=b.case_revision where role_name='benefactor' and b.payer_email=em and q.owner_id<>u));
 end if;
 if op='create' then
 select * into f from nimena_v3_config.form_profiles where rule_version='AGM-2026-12-12-v1' and grade=p->>'grade';
 if not found or not ((role_name='applicant' and f.entry_mode='applicant') or (role_name='nominator' and f.entry_mode='authorized_nomination')) then raise exception 'Invalid grade or entry authority'; end if;
 insert into nimena_v3_config.intake_cases(owner_id,rule_version,grade,route_code,form_code,form_version) values(u,f.rule_version,f.grade,p->>'route',f.form_code,f.form_version) returning * into c;
 insert into nimena_v3_config.intake_snapshots values(c.id,c.revision,to_jsonb(c),now());
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,c.id); return to_jsonb(c);
 end if;
 if op='respond' then
 if role_name<>'benefactor' or auth.jwt()->>'aal' is distinct from 'aal2' or p->>'decision' not in ('confirmed','declined') then raise exception 'Authenticated benefactor MFA required'; end if;
 select * into req from nimena_v3_config.benefactor_requests where id=(p->>'id')::uuid;
 if not found then raise exception 'Request unavailable'; end if;
 select * into c from nimena_v3_config.intake_cases where id=req.case_id for update;
 update nimena_v3_config.benefactor_requests set state=p->>'decision',confirmed_by=u,responded_at=now() where id=req.id and payer_email=em and c.owner_id<>u and state='pending' and expires_at>now() and case_revision=c.revision returning * into req;
 if not found then raise exception 'Request unavailable or expired'; end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,req.id);return jsonb_build_object('state',req.state);
 end if;
 cid:=(p->>'case_id')::uuid;
 select * into c from nimena_v3_config.intake_cases where id=cid for update;
 if not found then raise exception 'Case unavailable'; end if;
 own:=c.owner_id=u; assigned:=role_name='reviewer' and auth.jwt()->>'aal'='aal2' and exists(select 1 from nimena_v3_config.reviewer_assignments a where a.case_id=cid and a.reviewer_id=u and a.enabled);
 if not (own or coalesce(assigned,false)) then raise exception 'Case unavailable' using errcode='42501'; end if;
 if op='detail' then return jsonb_build_object('case',to_jsonb(c),'assigned',coalesce(assigned,false),'benefactors',case when own then (select coalesce(jsonb_agg(to_jsonb(b)-'confirmed_by'),'[]'::jsonb) from nimena_v3_config.benefactor_requests b where b.case_id=cid) else '[]'::jsonb end,'reports',(select coalesce(jsonb_agg(to_jsonb(r) order by r.recorded_at desc),'[]'::jsonb) from nimena_v3_config.cm3_reports r where r.case_id=cid and assigned)); end if;
 if (p->>'revision')::integer is distinct from c.revision then raise exception 'Stale case revision'; end if;
 if op in ('save','ready') then
 if not own or role_name not in ('applicant','nominator') or c.state<>'draft' then raise exception 'Draft owner required'; end if;
 errors:=nimena_v3_config.validate_intake(c.route_code,p->'payload',op='ready');
 if cardinality(errors)>0 then return jsonb_build_object('errors',to_jsonb(errors)); end if;
 update nimena_v3_config.benefactor_requests set state='revoked' where case_id=cid and state in ('pending','confirmed');
 update nimena_v3_config.intake_cases set payload=p->'payload',revision=revision+1,state=case when op='ready' then 'test_ready' else 'draft' end,updated_at=now() where id=cid returning * into c;
 insert into nimena_v3_config.intake_snapshots values(c.id,c.revision,to_jsonb(c),now());
 elsif op='request_benefactor' then
 if not own or c.grade='honorary' or role_name<>'applicant' or p->>'consent' is distinct from 'yes' then raise exception 'Applicant consent required'; end if;
 target_email:=lower(btrim(p->>'email'));
 if target_email is null or target_email=em or length(target_email)>254 or target_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Invalid independent payer email'; end if;
 update nimena_v3_config.benefactor_requests set state='revoked' where case_id=cid and case_revision=c.revision and purpose=p->>'purpose' and state='pending' and expires_at<=now();
 insert into nimena_v3_config.benefactor_requests(case_id,case_revision,payer_email,purpose,limit_kobo,expires_at) values(cid,c.revision,target_email,p->>'purpose',(p->>'limit_kobo')::bigint,now()+interval '7 days') returning id into rid;
 elsif op='revoke_benefactor' then
 if not own then raise exception 'Applicant required'; end if;
 update nimena_v3_config.benefactor_requests set state='revoked' where id=(p->>'id')::uuid and case_id=cid and state in ('pending','confirmed');
 if not found then raise exception 'Request unavailable'; end if;
 elsif op='cm3' then
 if not coalesce(assigned,false) or own or c.route_code<>'CM3' or c.state<>'test_ready' or p->>'conflict_free' is distinct from 'yes' then raise exception 'Assigned independent CM3 reviewer with MFA required'; end if;
 calc:=nimena_v3_config.cm3_calculate(p->'report'); if calc->>'status'='PENDING' then raise exception 'No verified periods'; end if;
 insert into nimena_v3_config.cm3_reports(case_id,case_revision,reviewer_id,report,calculation) values(cid,c.revision,u,p->'report',calc) returning id into rid;
 else raise exception 'Unknown operation';
 end if;
 insert into nimena_v3_config.audit(actor_id,action,object_id) values(u,op,coalesce(rid,cid));
 return jsonb_build_object('case',to_jsonb(c),'calculation',calc,'id',rid);
end $$;
revoke all on all functions in schema nimena_v3_config from public,anon,authenticated,service_role;
grant usage on schema nimena_v3_config to authenticated;
grant execute on function nimena_v3_config.dispatch(text,jsonb) to authenticated;
create function public.v3_isolated_workspace(op text,p jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$ select nimena_v3_config.dispatch(op,p) $$;
revoke all on function public.v3_isolated_workspace(text,jsonb) from public,anon,service_role;
grant execute on function public.v3_isolated_workspace(text,jsonb) to authenticated;
-- No production migration. Test using explicit isolated actors; no automatic assignment.
