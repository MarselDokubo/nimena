-- Run only after migrations 009–012 on an isolated test copy.
-- No identities or institutional standing are fabricated by this test.
begin;
do $test$
declare x jsonb; k text; signature text;
begin
 if nimena_v3_config.professional_sponsorship_clear('00000000-0000-0000-0000-000000000000') then raise exception 'Unknown case clears sponsor gate';end if;
 x:=nimena_v3_config.sponsor_records(jsonb_build_object('phone','private','benefactor_email','private',
 'qualification_records','[{"institution":"Example","qualification":"B.Eng.","number":"SECRET","evidence":"SECRET","catalog_review_fields":[]}]',
 'publication_records','[{"title":"Example","evidence":"SECRET","citation":"Example citation"}]','experience_records','invalid JSON'));
 if x?'phone' or x?'benefactor_email' or x?'experience_records' or x::text like '%SECRET%' or x::text like '%catalog_review_fields%' then raise exception 'Sponsor projection exposes restricted data';end if;
 if ((x->>'qualification_records')::jsonb->0->>'institution') is distinct from 'Example' then raise exception 'Projection loses permitted qualification';end if;
 foreach signature in array array['nimena_v3_config.professional_sponsor_eligible(uuid,uuid,boolean)','nimena_v3_config.professional_sponsorship_clear(uuid)','nimena_v3_config.professional_sponsor_dispatch(text,jsonb)','nimena_v3_config.sponsor_records(jsonb)'] loop
  foreach k in array array['anon','authenticated','service_role'] loop
   if has_function_privilege(k,signature,'execute') then raise exception 'Unexpected helper grant % %',k,signature;end if;
  end loop;
 end loop;
 foreach k in array array['professional_endorsements','professional_endorsement_events'] loop
  if not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='nimena_v3_config' and c.relname=k and c.relrowsecurity) then raise exception 'Missing RLS %',k;end if;
  if has_table_privilege('authenticated','nimena_v3_config.'||k,'select') or has_table_privilege('anon','nimena_v3_config.'||k,'select') then raise exception 'Direct endorsement access %',k;end if;
 end loop;
end$test$;
rollback;
-- Required authenticated fixture cases (do not substitute fabricated clearance):
-- U05a: applicant selects eligible sponsor A; zero endorsements; select B; zero.
-- U05b: duplicate/self/expired standing/NSE-only ordinary Fellow rejected.
-- U05c: AAL1 sponsor cannot list/read/respond; unrelated AAL2 sponsor cannot read.
-- U05d: incomplete KYC or missing explicit attestation rejected.
-- U05e: two valid AAL2 endorsements on current locked revision clear; one does not.
-- U05f: clarification round trip exposes no confidential comments.
-- U05g: withdrawal, expiry, correction/resubmission and replacement retain historical evidence and hold gate.
-- U05h: professional_finding and cm3 blocked until relevant sponsor gate cleared.
