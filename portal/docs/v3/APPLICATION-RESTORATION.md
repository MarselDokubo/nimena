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

## Before deployment (release blockers)
1. Apply SQL 009 to an isolated test database with same baseline; test owner upload/read/delete, wrong case/route/role, anonymous access, duplicate passport, size/MIME, concurrent upload/lock, post-lock immutability, legacy storage access and snapshot linkage. Do not apply to live shared database until accepted.
2. Wire scanner and restricted reviewer viewing, scan digest and independent verification, correction and supersession. The scan gate blocks acceptance until then.
3. Complete the route criterion/evidence matrix (mandatory/conditional/alternative), including multiple criterion links, metadata, acceptable non-upload evidence, approved readiness checks, and document/version locks.
4. Execute SQL 010 and structured-record regression tests, including direct RPC validation, incomplete draft recovery, final validation, stale revisions, legacy snapshots, editor compatibility and printable output. Restore revised Fellowship-specific structured records and validate rules.
5. Verify print/PDF, approved document fonts and long records. Add account-free benefactor confirmation and other open corrections in the consolidated release.
6. Full build, lint and authenticated browser acceptance, U02–U04/U26 and parent-guide regression tests. Do not deploy individual partial commits.
