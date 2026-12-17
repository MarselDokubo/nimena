# V3 application restoration — staged package A1

Baseline e2656eb; retain V2 applicant design and controls, implement the parent guide (7 Dec 2026), Addendum v0.1 (15 Dec 2026) and approved Schedule 3 together. This commit is not a production release.

## Implemented in this candidate
- Original letterhead, separate personal/contact/route sections, actual evidence inventory, support state, declaration and official-use section, grade-appropriate review body.
- V2-style passport picker and document picker inside the V3 wizard; uploads through authenticated server actions and private case-scoped storage, no service key in preview.
- SQL candidate 009: bucket/RLS, draft owner only, immutable upload snapshots at test intake lock, quarantine acceptance gate. Existing reference records are preserved.
- Applicant-friendly evidence prompts for all 17 configured routes; every mapped criterion was checked against the current route-field catalogue. Prompts are not a substitute for the final evidence sufficiency gate.
- No file or upload is treated as verified. No payment, registration, approval or membership decision is activated.

## A2 — structured record restoration
- Reuses the original V2 qualification, experience and background editors with optional V3 state callbacks, retaining V2 defaults.
- Restores six record groups, searchable academic selectors, dates, current employment and maritime-specific records; saves record arrays in the existing revisioned payload and prints them in the original form sections.
- Regression script: `node scripts/test-v3-structured-records.mjs` from the portal directory (requires installed TypeScript dependency). The script tests the JS/TS validator only, not the SQL RPC or browser.
- Adds SQL 010 validation for record shape, size, applicability, dates, award status and engine power, retaining the original validator. Drafts may contain incomplete rows; final intake rejects incomplete entered rows. Records are claims, not verified service or eligibility findings.
- Fellowship-specific publication/AGM checklist and formal contributions, exact revised minimums, controlled geography and catalogue extension, route-required record/evidence sufficiency gates and correction/resubmission remain pending. Do not infer policy approval from the restored UI.

## A3 — corrections, evidence retention and guest confirmation
- SQL 011 adds reviewer-requested corrections, applicant reopening, revision history, resubmission, old document preservation and temporary review/sponsorship pause. Storage exclusion is logical, not destruction of prior evidence. Verify exact workflow and audit with both actors.
- Guest response production companion candidate: e2e54da4cc51723b39ab347f20438126c90c9d4c, based on 269dcc0. Reuses service-only guest RPC already present in live Supabase and existing Resend. Applicant dashboard supports upgrading the existing delivered account-login invitation to a guest invitation and displays partial commitment.
- No new scanner infrastructure. Quarantine and clean-only acceptance remain enforced; never fabricate clean scan or verified authenticity. Real reviewer file viewing remains unavailable until the trusted scanning path is integrated. 
- Pending: review the live guest RPC migration history and run expired/used/invalid link, OTP rate/attempt, stale revision, response and email provider tests. Do not deploy either companion until build, database and browser checks pass.

## A4 — Fellowship records and applied guest migration
- Standard-route publication citations, AGM attendance and institutional contribution editors restored, with printable records, distinct-entry checks and versioned persistence. Standard numerical screening guidance is not an eligibility approval; actual transition and Chairman exception authority, standing and endorsement gates remain outstanding.
- Historical live guest migration 20261216120504 copied into docs for reproducibility; it was already applied before A3/A4 and must not be applied twice.
- Separate actual confirmed amount is displayed in the printed application; commitment is not settlement.

## A5 — reviewer verification and secure document download
- Controlled verification method, independent authenticity/validity/relevance/acceptance findings, source reference and reason; server-side consistency checks. Reference records can be assessed independently; uploaded evidence remains quarantined.
- Exact-case/revision reviewer download route and RLS are staged for clean documents only, with reviewer office, assignment and MFA. No scanner configured or fabricated clean verdict.
- Retain original metadata, findings and supersession history. This package cannot pass live document acceptance until a real scanning service and verification source are available.

## Static consistency check
- Corrected SQL dollar-quote delimiters and checked reviewer predicate parentheses. The migrations remain unapplied; this is not a PostgreSQL execution or integration test.

## B1 — professional sponsorship
- Reuses V2 opt-in verified directory, member roles, financial validity and Fellowship verification, plus V2-style KYC and request/clarification/withdrawal interface. Adds explicitly authorised dual-test sponsor actors only; migration assigns none.
- Two separate sponsors, exact locked revision, MFA, KYC, private comments, historical correspondence, live standing revalidation, and a central gate for current professional assessment and CM3. Existing evidence screening may run while sponsorship is pending.
- Ordinary Fellowship requires NIMENA Fellowship. No NSE alternative or exceptional admission route inferred; actual operative clauses needed. Honorary nomination remains blocked at professional assessment until its distinct gates are implemented.
- Sponsor dashboard is in-portal; new email notification outbox, Secretariat verified-directory administration, complete sponsor-facing evidence redaction/access, and later institutional transition integration remain outstanding. No approved sponsor identities or financial records were created.
- Shared database test migration only. Run SQL 012 in an isolated copy with V2 directory schema and explicit actors; test two valid distinct sponsors, MFA, stale revision, self/duplicate/ineligible selection, withdrawn/expired standing, confidentiality and correction. Current shared test directory returned zero opt-in financially current records; positive end-to-end test requires authorised fixtures.

- Added MFA enrolment/challenge authorisation for explicitly assigned V3 sponsors and server-side projection of sponsor-visible records. SQL regression file tests helper privileges, RLS, unknown-case gate and restricted projection; not yet executed.

## B2 — institutional review and nomination
- Staged independent assigned-office queues, MFA, V2 appointment validation, revision-bound Secretariat screening, separate Committee/Board recommendation and chair, National Chairman, Council and exact locked single-case list approval. Returns preserve recorded history.
- Council-led nomination entry requires authorized MFA appointment and separate independent verification of non-membership, identity, contribution and collective motion. Individual route is held until the operative authority is confirmed.
- No actual payment clearance, operative evidence matrix, assignments or institutional decisions inserted. CM3 independent verification remains held. Batch lists, deferral recovery, professional adverse recommendations, finance integration, activation and certificates remain incomplete; do not present this candidate as production-ready.
- No deployment or live DB changes. Full migration and browser tests required.

## B3 — Paystack sandbox
- Staged application fee ledger and applicant checkout/verification UI for Student, Graduate and Associate (A003–A005). Paystack sandbox test transactions remain separate from live finance clearance. Honorary nomination is not charged. Corporate/Fellow transaction classification and other charges are outstanding.
- Existing production-side test secret is used through a separate authenticated bridge candidate; do not copy secrets into the shared preview. Requires coordinated migration and bridge deployment. No gateway transaction executed in this round.
- Reviewer draft and correction controls now use explicit applicant/nominator ownership, not merely the presence of a form profile.

- The sandbox initial fee gate is current-revision and provider-verified; a reversal, stale revision, correction or amount mismatch blocks it. Actual fee clearance is separately displayed and is never written by the sandbox service.
- Production companion commit: 3ecc39932e1f1a53d4116ffbbb3dfeea8f855fc1. Manual return to preview and verify; automatic signed webhook reconciliation not included. The companion is staged, not deployed.
- SQL regression script included below; run on test copy only.

## B4 — post-approval and certificate preparation
- SQL 015 extends sandbox payments for ordinary new Student, Graduate and Associate: application, admission, full-year subscription. Exact final-list gate for post-approval charges; full-year subscription is a test assumption only. Production companion d525a5ed5dbbd42b64b2ae0f80e2f14be5a08caa forwards the selected charge.
- SQL 016 adds provider-verified payment packet, separate Finance reconciliation, Secretariat conditions/effective-date check and unique TEST-V3 register number. Reversal invalidates current test status. Existing members are excluded; no official register, roles, membership rights or progression number changes.
- SQL 017 adds grade-specific approved V2 template selection, immutable register/template snapshots, draft versions, separate National Chairman certificate queue, return-for-correction, and staff-only unsigned V2 design specimen. Current database has one Graduate template and zero approved asset-complete templates. Official rendering, artifact-bound signing, endorsement, issuance, verification and recognition remain blocked. Specimen renderer is not approved typography and is not a credential.
- Migrations and integration tests remain outstanding. No live data changes or deployment. No assumption of approved live proration, conferral amount, progression fees, waivers or financial standing.

### B4 static review and acceptance plan
- Static consistency checks completed for transaction boundaries, dollar delimiters, exact charge and final-list guards, unique register, current payment binding, assigned-office MFA and blocked certificate release. These are source checks only, not SQL execution or a build.
- Run `tests/017-post-approval-certificate-regression.sql` in the isolated acceptance environment after all staged migrations. The authenticated fixture scenarios remain outstanding.
- If a reversal occurs after test activation, current membership is held; post-activation recovery/reconciliation requires a separate controlled recovery action (not yet implemented).
- Live charging, progression, honorary payer/conferral authority, approved certificate assets, secure signing, official activation and actual release remain disabled.

## B5 — Administration Control Centre
- SQL 018: distinct admin/auditor actors require existing V2 test access and system_admin role or current auditor appointment respectively, plus MFA for reports/actions. No actors granted by migration.
- Paginated searchable applications, case assignment, appointments, sponsor directory, tariff catalogue, sandbox payments, test register, audit, administrative changes and configuration request screens. Only assign existing eligible appointments. Committee/Board assignment synchronises reviewer access. Removal disables rather than deletes.
- V3-only directory holds suspend sponsor eligibility without overriding opt-in, financial standing or V2 source records. Change reasons and authority are recorded with before/after snapshots. Auditors cannot mutate.
- Appointment creation, live tariff activation, register corrections, independent directory verification and operative criterion changes are recorded as configuration requests, not automatically approved or applied. No administrative bypass of professional decisions, payment verification, membership or certificate issuance.
- Candidate is staged, not migrated/deployed. Need authorised admin/auditor actors and positive/negative tests. Reporting CSV/PDF exports, production notifications and full institutional administration remain outstanding.

- CSV export is available for the selected report page, with the same MFA/role checks and formula-injection mitigation. SQL regression assertions are staged; authenticated and database execution remain outstanding. The existing database currently has zero current system-admin role records, zero current auditor appointments and zero enabled tariffs. No new privileges have been granted.
- Draft application counts are separated from Secretariat screening. The assignment operation rejects unknown review bodies.

## B6a — registration and recovery
- Reuses existing PKCE signup/recovery pages and password validation; preview-specific fixed callback origin and explicit enable flags. No service secret required in shared preview.
- SQL 019 permits newly confirmed dedicated accounts to enrol as applicant only, with current privacy consent, no existing V2 role/test access/appointment, no re-enabling disabled identities. Policy starts empty/disabled.
- Requires exact preview callback allowlisting in Supabase, email delivery configuration, privacy version and explicit registration policy activation. Existing V2 auth trigger may grant a public role and consequently block V3 self-enrolment; inspect and test before activation. No auth settings changed.
- No live signup, recovery or migration executed.

## Before deployment (release blockers)
1. Apply SQL 009 to an isolated test database with same baseline; test owner upload/read/delete, wrong case/route/role, anonymous access, duplicate passport, size/MIME, concurrent upload/lock, post-lock immutability, legacy storage access and snapshot linkage. Do not apply to live shared database until accepted.
2. Wire scanner and restricted reviewer viewing, scan digest and independent verification, correction and supersession. The scan gate blocks acceptance until then.
3. Complete the route criterion/evidence matrix (mandatory/conditional/alternative), including multiple criterion links, metadata, acceptable non-upload evidence, approved readiness checks, and document/version locks.
4. Execute SQL 010 and structured-record regression tests, including direct RPC validation, incomplete draft recovery, final validation, stale revisions, legacy snapshots, editor compatibility and printable output. Restore revised Fellowship-specific structured records and validate rules.
5. Verify print/PDF, approved document fonts and long records. Add account-free benefactor confirmation and other open corrections in the consolidated release.
6. Full build, lint and authenticated browser acceptance, U02–U04/U26 and parent-guide regression tests. Do not deploy individual partial commits.
