-- Phase 1: isolated configuration foundation, not a release or a billing activation.
-- Baseline: b590cb37ca151e1736a2fffe36bc817305498905.
-- Source: Addendum v0.1 dated 2026-12-15 §§2–5, 8, 12, 17; Schedule 3 Rev.0.
-- AGM approval of governing instruments 2026-12-12, confirmation NIMENA/GI/SR/2026.
-- Actual AGM minute, financial commencement, transaction mappings, complete operative
-- Fellowship exceptions and implementation acceptance must be recorded separately.
-- These tables are NOT read by the existing portal, and no existing rows/functions are changed.
-- Run only on an isolated test database or inside a transaction that is rolled back.
-- Subsequent migration/release requires acceptance, reconciliation, and an explicit cutover.
create schema nimena_v3_config;
revoke all on schema nimena_v3_config from public, anon, authenticated, service_role;
create table nimena_v3_config.rule_baselines (
 version text primary key, source_reference text not null, source_date date not null,
 instruments_approved_on date not null, qualification_effective_on date not null,
 approval_confirmation_reference text not null, actual_agm_minute_reference text,
 financial_commencement_on date, implementation_accepted_at timestamptz,
 release_enabled boolean not null default false,
 check (not release_enabled) -- phase 1 hard stop; later reviewed migration required
);
insert into nimena_v3_config.rule_baselines values
 ('AGM-2026-12-12-v1','Addendum v0.1; NIMENA/SCH-03/MQGS/2026 Rev.0; NIMENA/SCH-05A/MRA/2026; NIMENA/SCH-13/BFR/2026','2026-12-15','2026-12-12','2026-12-12','NIMENA/GI/SR/2026',null,null,null,false);
create table nimena_v3_config.form_profiles (
 rule_version text not null references nimena_v3_config.rule_baselines(version),
 grade text not null check (grade in ('student','graduate','associate','corporate','fellow','honorary')),
 form_code text not null, form_version integer not null check(form_version>0),
 label text not null, review_body text not null check(review_body in ('committee','board')),
 entry_mode text not null check(entry_mode in ('applicant','authorized_nomination')),
 source_clause text not null, capture_scope text not null, safeguards text not null,
 primary key(rule_version,grade), unique(rule_version,form_code,form_version),
 check((grade='honorary')=(entry_mode='authorized_nomination')),
 check((grade in ('fellow','honorary'))=(review_body='board'))
);
insert into nimena_v3_config.form_profiles
(rule_version,grade,form_code,form_version,label,review_body,entry_mode,source_clause,capture_scope,safeguards)
select 'AGM-2026-12-12-v1',grade,code,1,label,body,mode,clause,capture,safeguards from (values
('student','STU-APP','Student Membership Application','committee','applicant','4','Programme or training, institution/provider, level, enrolment/placement status, dates, identifier and supervisor where applicable','Developmental membership; no Corporate or Fellowship sponsor requirement.'),
('graduate','GRA-APP','Graduate Membership Application','committee','applicant','5','Selected qualification pathway, award/CoC, verified training or service as applicable, development status','Graduate service profile is separate from CM3; no Corporate or Fellowship sponsor requirement.'),
('associate','ASS-APP','Associate Membership Application','committee','applicant','6, 6.1','Allied discipline, qualification, practice periods, responsibilities, relevance, CPD/references, equivalence narrative as applicable','Discretion/equivalence requires a recorded institutional finding; not a Corporate bypass.'),
('corporate','COR-APP','Corporate Membership Application','committee','applicant','7','Principal CM route, qualification/standing, responsible practice, ethics, safety, CPD, applicable competence portfolio and professional review','Two professional sponsor endorsements; no statutory licence, CoC or COREN registration conferred.'),
('fellow','FEL-APP','Fellowship Application','board','applicant','9','Membership history, pathway, standing, experience, CV, qualifications, leadership, publications, AGM attendance, service, mentorship and impact','Ordinary two distinct financially current NIMENA Fellows; exceptions require actual operative authority.'),
('honorary','HFN-NOM','Honorary Fellowship Nomination','board','authorized_nomination','10','Nominee identity, non-membership verification, contributions, integrity, nomination grounds, authority, evidence, contact and funding as applicable','No self-application or self-nomination; distinguish Council motion from conferral.')
) f(grade,code,label,body,mode,clause,capture,safeguards);
create table nimena_v3_config.route_profiles (
 rule_version text not null, grade text not null, route_code text not null,
 label text not null, source_clause text not null, capture_scope text not null,
 evidence_scope text not null, interpretation text not null,
 enabled boolean not null default false check(not enabled),
 primary key(rule_version,grade,route_code),
 foreign key(rule_version,grade) references nimena_v3_config.form_profiles(rule_version,grade)
);
insert into nimena_v3_config.route_profiles
(rule_version,grade,route_code,label,source_clause,capture_scope,evidence_scope,interpretation)
select 'AGM-2026-12-12-v1',grade,route,label,clause,capture,evidence,interpretation from (values
('student','ST1','Approved academic programme','4(a)','Programme/institution/level/status/dates','Current enrolment or admission/status confirmation','Recognised approved relevant programme; no professional competence determination.'),
('student','ST2','Approved cadetship or training','4(b)','Training provider, programme/status/dates','Cadetship, officer-trainee, technical or vocational training confirmation','Approved maritime-engineering training.'),
('student','ST3','Supervised early-career training','4(c)','Placement organisation, dates, duties, supervisor','Recognised attachment, internship or supervised training confirmation','Recognised training relevant to NIMENA.'),
('graduate','GM1','Academic graduate','5.1','Award, institution, discipline, level, completion, development status','Recognised degree or HND; certificate and transcript/confirmation where needed','Not yet Corporate-qualified.'),
('graduate','GM2','Engineering watchkeeper','5.2','CoC, issuer, issue/validity, qualification date, training/service, supervision','Approved STCW engineering officer CoC/equivalent AND approved cadetship/workshop training AND/OR at least 12 months verified relevant service as applicable','Preserve training and/or service alternative; separate Graduate profile; no CM3 test.'),
('graduate','GM3','Technical or vocational','5.3','Technical award, institution, level, date, practice, employer, duties, supervisor','Recognised technical/vocational award or technical HND not accepted under GM1, plus verified supervised practice','At least 2 years supervised relevant practice.'),
('associate','AM1','Allied university degree','6, 6.1','Degree, practice periods, responsibilities, relevance','Qualification and verified relevant practice','At least 3 years relevant professional practice.'),
('associate','AM2','HND or equivalent technical qualification','6, 6.1','Qualification, practice periods, responsibilities, relevance','HND/equivalent and verified practice','At least 5 years relevant practice; not a Corporate bypass.'),
('associate','AM3','Equivalent experience','6, 6.1','Equivalence narrative, roles, projects, references, relevance','Substantiated maritime/offshore/technical/scientific/regulatory experience','Competent authority finding required; no automatic conversion.'),
('corporate','CM1','Recognised institutional Corporate membership','7','Body, exact grade, number, admission/standing dates, relevance, retirement as applicable','Verify true competence-based Corporate membership and standing plus relevant engagement','Affiliate, student, graduate, associate or technician alone insufficient.'),
('corporate','CM2','Academic qualification and responsible practice','7','Degree/equivalent, completion, practice intervals, full-time study, approved postgraduate credit','Qualification and actual responsible practice; approved credit basis','Normally at least 4 years; postgraduate credit at most 2 years; no double count; HND not automatically degree-equivalent.'),
('corporate','CM3','Senior engineering CoC and service','7.4, 7.7.4, 8.2–8.4','Senior CoC, watchkeeper anchor, sea/shore intervals, responsible sea subsets, safety/training, duties, portfolio','Verified senior CoC, eligible time, training, independent competence and professional findings','Reviewer-entered numeric months; minimum sea 24, responsible sea 12 (subset), total credited 36, shore cap 12; OICEW alone insufficient.'),
('corporate','CM4','Responsible technical/professional practice','7','Qualification, responsibility, periods, relevance, projects, accountability, learning/registration findings','Qualification and verified relevant responsible practice, employer/reference records and technical outputs','At least 5 years responsible practice; purely administrative/commercial/clerical work insufficient.'),
('corporate','CM5','Recognised professional-body status','7','Body, exact senior designation, registration, recognition basis and relevant responsible practice','Verify credible senior corporate/chartered/professional/licensed/certified/equivalent standing and practice','External recognition is evidence, not automatic eligibility.'),
('fellow','F1','Standard Fellowship pathway','9; parent guide §§3,5','Corporate continuity, standing, years, publications, AGM, service, mentorship and impact','Membership and standing records, CV, qualifications, verified experience, publications, attendance, institutional service and endorsements','Normally 10 consecutive Corporate years; 15 cumulative relevant post-qualification years; 5 distinct published works and 5 AGM attendances; separate Board recommendation.'),
('honorary','individual','Individual nomination','10; parent guide §§3,9','Nominator identity/eligibility/standing/Fellowship, grounds, nominee contributions','Written nomination, CV/profile, verifiable contributions and authenticated endorsements','At least two distinct eligible nominators under parent guide, operative nomination rules must be reconciled before enablement.'),
('honorary','council','Council-led nomination','10; parent guide §§3,9','Motion, date, collective authority, minutes/resolution, authorized Secretariat entry','Authenticated formal Council motion and contribution evidence','No invented two-individual-nominator gate; later Council conferral distinct.')
) r(grade,route,label,clause,capture,evidence,interpretation);
create table nimena_v3_config.monetary_catalogue (
 rule_version text not null references nimena_v3_config.rule_baselines(version),
 charge_code text not null check(charge_code ~ '^[A-I][0-9]{3}$'), basis text not null,
 purpose text not null, amount_minor bigint check(amount_minor>=0),
 currency text not null check(currency in ('NGN','USD')),
 amount_kind text not null check(amount_kind in ('fixed','exempt','minimum','equivalent','authority_defined')),
 charging_condition text not null, obligation_group text not null,
 approved_authority text not null default 'NIMENA/SCH-05A/MRA/2026',
 actual_commencement_on date, enabled boolean not null default false check(not enabled),
 primary key(rule_version,charge_code,basis),
 check((amount_kind='authority_defined')=(amount_minor is null)),
 check(amount_kind<>'exempt' or amount_minor=0),
 check(amount_kind<>'equivalent' or currency='USD')
);
comment on column nimena_v3_config.monetary_catalogue.obligation_group is
'Candidate duplicate-charge grouping, NOT an invoice algorithm or approved transaction mapping; enforce on future case/period scoped billing.';
insert into nimena_v3_config.monetary_catalogue
(rule_version,charge_code,basis,purpose,amount_minor,currency,amount_kind,charging_condition,obligation_group)
select 'AGM-2026-12-12-v1',code,basis,purpose,amount::bigint,currency,kind,condition,obligation from (values
('A001','fellow','Fellow application',2500000,'NGN','fixed','submission','FELLOW_INITIAL'),
('A002','corporate','Corporate application',1500000,'NGN','fixed','submission','A002'),
('A003','graduate','Graduate application',750000,'NGN','fixed','submission','A003'),
('A004','student','Student application',250000,'NGN','fixed','submission','A004'),
('A005','associate','Associate application',750000,'NGN','fixed','submission','A005'),
('A006','fellow','Fellow admission',50000000,'NGN','fixed','after approval','FELLOW_ADMISSION'),
('A007','corporate','Corporate admission',3000000,'NGN','fixed','after approval; no cumulative A011/A012','CORPORATE_ADMISSION_OR_PROGRESSION'),
('A008','graduate','Graduate admission',1000000,'NGN','fixed','after approval','A008'),
('A009','student','Student admission',500000,'NGN','fixed','after approval','A009'),
('A010','associate','Associate admission',1250000,'NGN','fixed','after approval','A010'),
('A011','graduate_to_corporate','Graduate-to-Corporate progression',1500000,'NGN','fixed','after approval including record-update processing','CORPORATE_ADMISSION_OR_PROGRESSION'),
('A012','associate_to_corporate','Associate-to-Corporate progression',1500000,'NGN','fixed','after approval including record-update processing','CORPORATE_ADMISSION_OR_PROGRESSION'),
('A013','corporate_to_fellow','Corporate-to-Fellow assessment/progression',2500000,'NGN','fixed','submission or otherwise approved stage; no automatic stacking A001','FELLOW_INITIAL'),
('A014','honorary','Honorary nomination',0,'NGN','exempt','no application/processing charge','A014'),
('A015','honorary','Honorary conferral',250000000,'NGN','minimum','after approval; approved payer/funding; minimum amount','A015'),
('A016','fellow','Fellowship fee',50000000,'NGN','fixed','same obligation as A006','FELLOW_ADMISSION'),
('B001','fellow','Annual subscription — fellow',4000000,'NGN','fixed','annual; no overlapping categories; approved proration basis required','ANNUAL_SUBSCRIPTION'),
('B002','corporate','Annual subscription — corporate',2500000,'NGN','fixed','annual; no overlapping categories; approved proration basis required','ANNUAL_SUBSCRIPTION'),
('B003','graduate','Annual subscription — graduate',1000000,'NGN','fixed','annual; no overlapping categories; approved proration basis required','ANNUAL_SUBSCRIPTION'),
('B004','associate','Annual subscription — associate',1250000,'NGN','fixed','annual; no overlapping categories; approved proration basis required','ANNUAL_SUBSCRIPTION'),
('B005','student','Annual subscription — student',300000,'NGN','fixed','annual; no overlapping categories; approved proration basis required','ANNUAL_SUBSCRIPTION'),
('B006','retired_fellow','Annual subscription — retired fellow',1500000,'NGN','fixed','approved eligibility; no overlapping categories; approved proration basis required','ANNUAL_SUBSCRIPTION'),
('B007','retired_corporate','Annual subscription — retired corporate',1000000,'NGN','fixed','approved eligibility; no overlapping categories; approved proration basis required','ANNUAL_SUBSCRIPTION'),
('B008','overseas_fellow','Annual subscription — overseas fellow',10000,'USD','equivalent','approved conversion/channel; no overlapping categories; approved proration basis required','ANNUAL_SUBSCRIPTION'),
('B009','overseas_corporate','Annual subscription — overseas corporate',7500,'USD','equivalent','approved conversion/channel; no overlapping categories; approved proration basis required','ANNUAL_SUBSCRIPTION'),
('B010','honorary','Annual subscription — honorary',0,'NGN','exempt','exempt unless CONIM expressly determines specific service/activity treatment; no overlapping categories; approved proration basis required','ANNUAL_SUBSCRIPTION'),
('C001','applicable','Reinstatement',1000000,'NGN','fixed','approved reinstatement plus applicable arrears/current dues','C001'),
('C002','applicable','Record regularisation',750000,'NGN','fixed','authorized substantial reconstruction; institutional-error waiver where applicable','C002'),
('C003','applicable','Prolonged-inactivity reactivation',1250000,'NGN','fixed','approved special processing only','C003'),
('D001','applicable','Fellow development levy',2000000,'NGN','fixed','relevant-year approval','D001'),
('D002','applicable','Corporate development levy',1500000,'NGN','fixed','relevant-year approval','D002'),
('D003','applicable','Graduate/Associate development levy',750000,'NGN','fixed','relevant-year approval','D003'),
('D004','applicable','Student development levy',200000,'NGN','fixed','relevant-year approval','D004'),
('D005','applicable','Project/special levy',null,'NGN','authority_defined','separately approved purpose, amount, deadline and channel','D005'),
('E001','member','AGM',2000000,'NGN','fixed','actual event/circular','E001'),
('E001','non_member','AGM',3000000,'NGN','fixed','actual event/circular','E001'),
('E001','student','AGM',750000,'NGN','fixed','actual event/circular','E001'),
('E002','member','Conference',3500000,'NGN','fixed','actual event/circular','E002'),
('E002','non_member','Conference',5000000,'NGN','fixed','actual event/circular','E002'),
('E002','student','Conference',1000000,'NGN','fixed','actual event/circular','E002'),
('E003','member','One-day seminar',1000000,'NGN','fixed','actual event/circular','E003'),
('E003','non_member','One-day seminar',1500000,'NGN','fixed','actual event/circular','E003'),
('E003','student','One-day seminar',300000,'NGN','fixed','actual event/circular','E003'),
('E004','member','Workshop',2000000,'NGN','fixed','actual event/circular','E004'),
('E004','non_member','Workshop',3000000,'NGN','fixed','actual event/circular','E004'),
('E004','student','Workshop',750000,'NGN','fixed','actual event/circular','E004'),
('E005','member','Webinar',500000,'NGN','fixed','actual event/circular; authorized waiver may apply','E005'),
('E005','non_member','Webinar',750000,'NGN','fixed','actual event/circular; authorized waiver may apply','E005'),
('E005','student','Webinar',200000,'NGN','fixed','actual event/circular; authorized waiver may apply','E005'),
('E006','member','Late registration',500000,'NGN','fixed','after published deadline','E006'),
('E006','non_member','Late registration',500000,'NGN','fixed','after published deadline','E006'),
('E006','student','Late registration',200000,'NGN','fixed','after published deadline','E006'),
('E007','member','CPD certificate',250000,'NGN','fixed','if separately charged','E007'),
('E007','non_member','CPD certificate',250000,'NGN','fixed','if separately charged','E007'),
('E007','student','CPD certificate',100000,'NGN','fixed','if separately charged','E007'),
('F001','applicable','Member journal',500000,'NGN','fixed','actual commercial service','F001'),
('F002','applicable','Non-member journal',1000000,'NGN','fixed','actual commercial service','F002'),
('F003','applicable','Technical material',750000,'NGN','fixed','actual commercial service','F003'),
('F004','applicable','Exhibition booth',15000000,'NGN','fixed','actual commercial service','F004'),
('F005','applicable','Full-page advertisement',10000000,'NGN','fixed','actual commercial service','F005'),
('F006','applicable','Half-page advertisement',6000000,'NGN','fixed','actual commercial service','F006'),
('G001','applicable','Certificate reissue',750000,'NGN','fixed','genuine reissue; not first issue; no automatic H002 stacking','CERTIFICATE_REISSUE'),
('G002','applicable','ID reissue',500000,'NGN','fixed','genuine replacement','G002'),
('G003','applicable','Good-standing letter',500000,'NGN','fixed','verified standing; not compulsory application clearance','G003'),
('G004','applicable','Verification',500000,'NGN','fixed','authorized service/privacy basis','G004'),
('G005','applicable','Introduction letter',350000,'NGN','fixed','authorized request','G005'),
('G006','applicable','History/status letter',750000,'NGN','fixed','verified record','G006'),
('G007','applicable','Other chapter-transfer documentation',250000,'NGN','fixed','excludes free first relocation certificate under Schedule 11 clause 6.3','G007'),
('G008','applicable','Certified record copy',500000,'NGN','fixed','entitlement/confidentiality','G008'),
('G009','applicable','Attendance letter',250000,'NGN','fixed','verified attendance','G009'),
('G010','applicable','Express service',500000,'NGN','fixed','additional authorized service subject to capacity; no approval shortcut','G010'),
('H001','applicable','Exceptional profile reconstruction',500000,'NGN','fixed','not ordinary onboarding','H001'),
('H002','applicable','Digital credential reissue',300000,'NGN','fixed','if separately processed; no automatic stacking with G001','CERTIFICATE_REISSUE'),
('H003','applicable','Failed-payment administration',250000,'NGN','fixed','payer-attributable failure only; not platform/gateway failure','H003'),
('H004','applicable','Special data recovery',750000,'NGN','fixed','extraordinary service; not ordinary maintenance','H004'),
('I001','applicable','Optional Group Life Assurance',1000000,'NGN','fixed','annual affirmative opt-in and eligibility; payment is not cover; no standing impact','I001')
) f(code,basis,purpose,amount,currency,kind,condition,obligation);
-- An exact future case-version binding must be populated by the authorized new intake path.
-- Do not backfill existing records with rules that did not govern their original submission.
-- Configuration records are deliberately private; later RPCs must enforce ownership/roles/MFA.
alter table nimena_v3_config.rule_baselines enable row level security;
alter table nimena_v3_config.form_profiles enable row level security;
alter table nimena_v3_config.route_profiles enable row level security;
alter table nimena_v3_config.monetary_catalogue enable row level security;
revoke all on all tables in schema nimena_v3_config from public, anon, authenticated, service_role;
-- Migration self-check: fail atomically on missing coverage or accidental activation.
do $$
begin
 if (select count(*) from nimena_v3_config.form_profiles)<>6 then raise exception 'Form count'; end if;
 if (select count(*) from nimena_v3_config.route_profiles)<>17 then raise exception 'Route count'; end if;
 if (select count(*) from nimena_v3_config.monetary_catalogue)<>76 then raise exception 'Catalogue row count'; end if;
 if (select count(distinct charge_code) from nimena_v3_config.monetary_catalogue)<>62 then raise exception 'Catalogue code count'; end if;
 if exists(select 1 from nimena_v3_config.monetary_catalogue where enabled or actual_commencement_on is not null) then raise exception 'Premature charge activation'; end if;
 if exists(select 1 from nimena_v3_config.route_profiles where enabled) then raise exception 'Premature route activation'; end if;
 if exists(select 1 from nimena_v3_config.rule_baselines where release_enabled or implementation_accepted_at is not null) then raise exception 'Premature release'; end if;
 if (select amount_minor from nimena_v3_config.monetary_catalogue where charge_code='A003')<>750000 or
    (select amount_minor from nimena_v3_config.monetary_catalogue where charge_code='B003')<>1000000 then raise exception 'Graduate fee mismatch'; end if;
 if (select count(distinct obligation_group) from nimena_v3_config.monetary_catalogue where charge_code in ('A006','A016'))<>1 then raise exception 'Fellowship duplicate group'; end if;
 if (select count(distinct obligation_group) from nimena_v3_config.monetary_catalogue where charge_code in ('A007','A011','A012'))<>1 then raise exception 'Corporate duplicate group'; end if;
 if (select amount_minor from nimena_v3_config.monetary_catalogue where charge_code='A014')<>0 then raise exception 'Honorary nomination must be free'; end if;
 if (select amount_minor from nimena_v3_config.monetary_catalogue where charge_code='I001')<>1000000 then raise exception 'Insurance rate mismatch'; end if;
 if has_schema_privilege('authenticated','nimena_v3_config','USAGE') or has_schema_privilege('anon','nimena_v3_config','USAGE') then raise exception 'Config access leak'; end if;
end $$;
-- Known gap analysis / cutover checklist:
-- Existing v2-application-form.tsx: generic form/print/declaration, route-specific test steps.
-- Existing v2-test-intake.ts: specimen document groups are not institutional eligibility rules.
-- Implement distinct screens, typed conditional criterion/evidence matrix, actual version binding,
-- fresh declarations/endorsements on amendments and server-side validation before enabling.
-- Existing nimena_v2.tariffs/subscription_policies: provisional disabled records; never reprice
-- case_fee_test_invoices/subscription_test_invoices or switch on live charging by this migration.
-- New catalogue records approved rates only. Actual commencement, transaction mapping,
-- annual proration/conversion, concessions, settlement, refunds, and optional insurance remain gated.
-- Existing professional sponsorship is NOT a financial benefactor; separate consent, verified payer,
-- purpose/scope/expiry, invoice allocation and server settlement needed; no entitlement inferred.
-- CM3: accepted reviewer month method and working, verified nonoverlapping intervals,
-- separate senior CoC/competence gates; automatic date arithmetic disabled.
-- Board roster, ratification, quorum/voting, conflicts and complaints: validate S13 operative clauses.
-- Preserve existing approval chain; CONIM=Council, NEB not an added admission gate.
-- Preserve register/history, certificates disabled until approved assets and exact-artifact signing.
-- Do not migrate fictional records to official membership; reconcile and test before any promotion.
