create table public.policy_versions (code text primary key, title text not null, status text not null check(status in ('draft','approved','retired')), source_note text not null);
create table public.membership_grades (policy_code text not null references public.policy_versions(code), code text not null, name text not null, designation text not null, admission_mode text not null check(admission_mode in ('application','progression','nomination')), primary key(policy_code,code));
create table public.membership_routes (policy_code text not null, grade_code text not null, code text not null, title text not null, clause text not null, guidance text not null, primary key(policy_code,grade_code,code), foreign key(policy_code,grade_code) references public.membership_grades(policy_code,code));
create table public.eligibility_rules (policy_code text not null,grade_code text not null,route_code text not null, metric text not null, comparison text not null check(comparison in ('minimum','maximum')), threshold integer not null check(threshold>=0), unit text not null, clause text not null, primary key(policy_code,grade_code,route_code,metric), foreign key(policy_code,grade_code,route_code) references public.membership_routes(policy_code,grade_code,code));
insert into public.policy_versions values ('schedule3-draft-2026','Schedule 3 — Membership Qualifications and Grades','draft','Comprehensive draft aligned with Bye-Law 2015 as amended in 2026; guidance only, not approved admission authority');
insert into public.membership_grades values
('schedule3-draft-2026','student','Student Member','StudNIMENA','application'),
('schedule3-draft-2026','graduate','Graduate Member','GradNIMENA','application'),
('schedule3-draft-2026','associate','Associate Member','ANIMENA','application'),
('schedule3-draft-2026','corporate','Corporate Member','MNIMENA','application'),
('schedule3-draft-2026','fellow','Fellow','FNIMENA','progression'),
('schedule3-draft-2026','honorary','Honorary Fellow','HFNIMENA','nomination');
insert into public.membership_routes values
('schedule3-draft-2026','student','ST1','Academic enrolment','4(a)','Approved relevant academic programme.'),
('schedule3-draft-2026','student','ST2','Cadetship or vocational training','4(b)','Approved maritime-engineering cadetship, officer-trainee, technical or vocational training.'),
('schedule3-draft-2026','student','ST3','Supervised early-career training','4(c)','Recognised relevant attachment, internship or supervised early-career training.'),
('schedule3-draft-2026','graduate','GM1','Academic graduate route','5.1','Recognised degree or HND in accepted discipline; not yet meeting Corporate requirements.'),
('schedule3-draft-2026','graduate','GM2','Seagoing developing-engineer route','5.2','Approved STCW engineering officer certificate normally comparable to OICEW III/1; approved cadetship, workshop training and/or at least 12 months verified relevant sea service. Interpretation requires professional review.'),
('schedule3-draft-2026','graduate','GM3','Technical-equivalence route','5.3','Recognised technical or vocational qualification or equivalent; at least two years supervised relevant practice.'),
('schedule3-draft-2026','associate','AM1','Allied degree route','6(a)','Relevant university degree and at least three years relevant professional practice.'),
('schedule3-draft-2026','associate','AM2','HND or equivalent technical route','6(b), 6.1','HND or equivalent and at least five years relevant practice; grade assessed against competence and progression.'),
('schedule3-draft-2026','associate','AM3','Experience equivalence','6(c)','Equivalent experience acceptable to CONIM; individual assessment.'),
('schedule3-draft-2026','corporate','CM1','NSE Corporate Member route','7.2','Current or qualifying retired good standing in NSE or equivalent recognised engineering institution; relevant engagement and professional review.'),
('schedule3-draft-2026','corporate','CM2','Accredited academic and professional-practice route','7.3','Recognised degree or accepted equivalent; four years responsible post-qualification practice; approved postgraduate credit at most two years; no double counting.'),
('schedule3-draft-2026','corporate','CM3','Seagoing senior marine-engineer equivalence route','7.4, 8.2–8.4','Second/First or Chief Engineer CoC; 36 months qualifying post-watchkeeper experience, including 24 months verified engineering sea service and 12 months responsible sea service within that total; at most 12 months approved shore credit; safety training and competence portfolio.'),
('schedule3-draft-2026','corporate','CM4','Shore-based marine engineering and allied-practice route','7.5','Accepted academic, professional or technical qualification and five years responsible relevant practice.'),
('schedule3-draft-2026','corporate','CM5','Recognised allied professional-institution route','7.6','Recognised corporate or equivalent senior professional status and relevant responsible practice acceptable to CONIM.'),
('schedule3-draft-2026','fellow','F1','Fellowship assessment','9','Normally ten consecutive years Corporate good standing and fifteen years post-qualification experience; leadership, impact and endorsements; separate Fellowship Requirements and exceptions govern.'),
('schedule3-draft-2026','honorary','HF1','Nomination and Council approval','10','Exceptional sustained verifiable contribution by a non-member; nomination and Council approval.');
insert into public.eligibility_rules values
('schedule3-draft-2026','graduate','GM3','supervised_practice','minimum',24,'months','5.3'),
('schedule3-draft-2026','associate','AM1','relevant_practice','minimum',36,'months','6(a)'),
('schedule3-draft-2026','associate','AM2','relevant_practice','minimum',60,'months','6(b)'),
('schedule3-draft-2026','corporate','CM2','post_qualification_practice_with_approved_credit','minimum',48,'months','7.3'),
('schedule3-draft-2026','corporate','CM2','approved_postgraduate_credit','maximum',24,'months','7.3'),
('schedule3-draft-2026','corporate','CM3','qualifying_post_watchkeeper_experience','minimum',36,'months','7.4'),
('schedule3-draft-2026','corporate','CM3','verified_engineering_sea_service','minimum',24,'months','7.4'),
('schedule3-draft-2026','corporate','CM3','responsible_sea_service_subset','minimum',12,'months','7.4'),
('schedule3-draft-2026','corporate','CM3','approved_shore_credit','maximum',12,'months','8.2'),
('schedule3-draft-2026','corporate','CM4','responsible_practice','minimum',60,'months','7.5');
alter table public.policy_versions enable row level security;
alter table public.membership_grades enable row level security;
alter table public.membership_routes enable row level security;
alter table public.eligibility_rules enable row level security;
revoke all on public.policy_versions,public.membership_grades,public.membership_routes,public.eligibility_rules from public,anon,authenticated;
grant select on public.policy_versions,public.membership_grades,public.membership_routes,public.eligibility_rules to authenticated;
create policy policy_read on public.policy_versions for select to authenticated using (not coalesce((auth.jwt()->>'is_anonymous')::boolean,false));
create policy grade_read on public.membership_grades for select to authenticated using (not coalesce((auth.jwt()->>'is_anonymous')::boolean,false));
create policy route_read on public.membership_routes for select to authenticated using (not coalesce((auth.jwt()->>'is_anonymous')::boolean,false));
create policy rule_read on public.eligibility_rules for select to authenticated using (not coalesce((auth.jwt()->>'is_anonymous')::boolean,false));
alter table public.application_drafts add column policy_code text, add column grade_code text, add column route_code text, add constraint draft_route_fk foreign key(policy_code,grade_code,route_code) references public.membership_routes(policy_code,grade_code,code) match full, add constraint draft_self_service_grade check(grade_code is null or grade_code in ('student','graduate','associate','corporate'));
grant insert(policy_code,grade_code,route_code), update(policy_code,grade_code,route_code) on public.application_drafts to authenticated;
