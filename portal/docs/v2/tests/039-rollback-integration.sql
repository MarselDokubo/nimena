
-- Transaction-scoped regression fixture. Never run as a source of institutional records.
-- All fixture users, scan results, decisions, outbox entries and payments are rolled back.
-- Mock storage metadata and scanner/payment responses exercise DB contracts only.
do $test$
declare
  ids jsonb:='{}'; k text; u uuid; h uuid; e record; l uuid; num text; pay_case uuid; p jsonb; ref text;
  actor uuid; nom uuid; sec uuid; board_user uuid; chair uuid; national uuid; council_user uuid; list_chair uuid; finance_user uuid; candidate uuid; applicant uuid; wrong_user uuid;
  record_data jsonb; review jsonb; package jsonb; rejected boolean; counts jsonb;
begin
 begin
  foreach k in array array['nominator','secretariat','board','board_chair','national_chair','council','council_chair','finance','candidate','applicant','wrong'] loop
   u:=gen_random_uuid();
   insert into auth.users(id,email,email_confirmed_at,aud,role,created_at,updated_at) values(u,'nimena-rollback-'||k||'-'||u::text||'@example.invalid',now(),'authenticated','authenticated',now(),now());
   insert into nimena_v2.test_access(user_id,enabled) values(u,true) on conflict(user_id) do update set enabled=true;
   ids:=ids||jsonb_build_object(k,u);
  end loop;
  nom:=(ids->>'nominator')::uuid;sec:=(ids->>'secretariat')::uuid;board_user:=(ids->>'board')::uuid;chair:=(ids->>'board_chair')::uuid;national:=(ids->>'national_chair')::uuid;council_user:=(ids->>'council')::uuid;list_chair:=(ids->>'council_chair')::uuid;finance_user:=(ids->>'finance')::uuid;candidate:=(ids->>'candidate')::uuid;applicant:=(ids->>'applicant')::uuid;wrong_user:=(ids->>'wrong')::uuid;
  foreach k in array array['secretariat','board','board_chair','national_chair','council','council_chair','finance'] loop
    insert into nimena_v2.appointments(user_id,office,authority,starts_at,ends_at) values((ids->>k)::uuid,k,'V2 controlled test appointment only; no institutional authority',now()-interval '1 hour',now()+interval '1 hour');
  end loop;
  -- Another independent Secretariat actor creates the Council-led test nomination.
  insert into nimena_v2.appointments(user_id,office,authority,starts_at,ends_at) values(nom,'secretariat','V2 controlled test appointment only; no institutional authority',now()-interval '1 hour',now()+interval '1 hour');
  perform set_config('request.jwt.claim.sub',nom::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',nom,'aal','aal2')::text,true);
  package:=jsonb_build_object('nominee_name','ROLLBACK FIXTURE — Fictional Nominee','nominee_profile','Fictional profile','nomination_letter','Synthetic nomination','nimena_contribution','Fictional contribution','maritime_contribution','Fictional maritime contribution','evidence_references','Mock evidence only','motion_text','Synthetic earlier nomination motion','motion_reference','FIXTURE-MOTION','motion_date',current_date::text);
  h:=nimena_v2.honorary_action('create',null,1,'council_led',package,null,null);
  rejected:=false;
  begin perform nimena_v2.honorary_action('submit',h,1,null,'{}',null,null);exception when others then if sqlerrm='Required nomination documents missing' then rejected:=true;else raise;end if;end;
  if not rejected then raise exception 'Missing nomination documents not blocked';end if;
  foreach k in array array['nomination_letter','nominee_profile','contribution_evidence','council_motion'] loop
   -- Mock DB metadata only; no actual storage object or file is created.
   insert into storage.objects(bucket_id,name,metadata) values('nimena-v2-evidence',nom::text||'/'||h::text||'/'||k||'/'||gen_random_uuid()::text||'_rollback.pdf',jsonb_build_object('size',16,'mimetype','application/pdf'));
  end loop;
  perform nimena_v2.honorary_action('submit',h,1,null,'{}',null,null);
  perform set_config('request.jwt.claim.sub',sec::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',sec,'aal','aal2')::text,true);
  review:='{"conflict_free":true,"nonmember_checked":true,"package_checked":true,"test_only_confirmed":true,"motion_checked":true,"register_reference":"FIXTURE-REGISTER","identity_reference":"FIXTURE-IDENTITY","contribution_reference":"FIXTURE-CONTRIBUTION","note":"Fictional rollback exercise","motion_verification_reference":"FIXTURE-MOTION-REVIEW"}'::jsonb;
  if nimena_v2.honorary_screen(h,1,review)<>h then raise exception 'Shared case not created';end if;
  rejected:=false;begin perform nimena_v2.honorary_route(h,1,'Rollback fixture routing',true);exception when others then if sqlerrm='Nomination evidence must be scanned and independently verified' then rejected:=true;else raise;end if;end;
  if not rejected then raise exception 'Unscanned evidence not blocked';end if;
  for e in select * from nimena_v2.evidence where case_id=h and version=1 loop
   -- Explicit mock response in rollback-only fixture, NOT a genuine malware scan.
   perform nimena_v2.honorary_record_scan(h,1,e.id,sec,e.object_path,encode(sha256(convert_to('rollback mock '||e.id::text,'UTF8')),'hex'),'clean','ROLLBACK MOCK ENGINE — not a real scan');
   perform nimena_v2.honorary_verify_evidence(h,1,e.id,'ROLLBACK-FIXTURE','Synthetic issuer reference only',true);
  end loop;
  if nimena_v2.honorary_route(h,1,'Rollback fixture routing',true)<>'board_review' then raise exception 'Honorary did not route to Board';end if;
  if exists(select 1 from nimena_v2.assignments where case_id=h and office in ('committee','committee_chair')) then raise exception 'Incorrect Committee assignment';end if;
  record_data:=jsonb_build_object('meeting_reference','FIXTURE-BOARD-MEETING','resolution_reference','FIXTURE-BOARD-RESOLUTION','meeting_date',current_date::text,'evidence_reference','FIXTURE-MINUTES','governance_reference','FIXTURE-QUORUM','participants',3,'votes_for',3,'votes_against',0,'abstentions',0,'recusals',0,'outcome','recommend','conditions','','note','Synthetic rollback only','quorum_confirmed',true,'participation_confirmed',true,'test_only_confirmed',true);
  perform set_config('request.jwt.claim.sub',board_user::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',board_user,'aal','aal2')::text,true);
  perform nimena_v2.record_collective_test(h,1,record_data,true);
  if nimena_v2.forward_collective_test(h,1,'Rollback board recommendation',true)<>'board_chair' then raise exception 'Board handoff failed';end if;
  perform set_config('request.jwt.claim.sub',chair::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',chair,'aal','aal2')::text,true);
  if nimena_v2.advance(h,1,'board_chair','approve','Rollback Board Chair',true)<>'national_chair' then raise exception 'Chair handoff failed';end if;
  perform set_config('request.jwt.claim.sub',national::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',national,'aal','aal2')::text,true);
  if nimena_v2.advance(h,1,'national_chair','approve','Rollback National Chair',true)<>'council' then raise exception 'National handoff failed';end if;
  perform set_config('request.jwt.claim.sub',council_user::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',council_user,'aal','aal2')::text,true);
  record_data:=record_data||'{"outcome":"approved","meeting_reference":"FIXTURE-COUNCIL-CONFERMENT","resolution_reference":"FIXTURE-CONFERMENT-RESOLUTION"}'::jsonb;
  rejected:=false;begin perform nimena_v2.record_test_council(h,1,record_data,true);exception when others then if sqlerrm='Council payer and funding references required' then rejected:=true;else raise;end if;end;
  if not rejected then raise exception 'Missing Council funding not blocked';end if;
  perform nimena_v2.record_test_council(h,1,record_data||'{"payer_reference":"FIXTURE-PAYER","funding_reference":"FIXTURE-FUNDING"}'::jsonb,true);
  l:=nimena_v2.prepare_test_final_list(array[h],true);
  perform set_config('request.jwt.claim.sub',list_chair::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',list_chair,'aal','aal2')::text,true);
  if nimena_v2.approve_test_list(l,1,'Rollback final-list approval',true)<>1 then raise exception 'Final list approval failed';end if;
  perform set_config('request.jwt.claim.sub',finance_user::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',finance_user,'aal','aal2')::text,true);
  perform nimena_v2.confirm_test_finance(h,1,true,'No real payment — rollback',true);
  perform set_config('request.jwt.claim.sub',sec::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',sec,'aal','aal2')::text,true);
  perform nimena_v2.record_test_recognition(h,1,'scheduled',current_date+1,'FIXTURE-EVENT','Fictional scheduled event',true);
  rejected:=false;begin perform nimena_v2.activate_test_member(h,1,current_date,true,'Rollback premature activation',true);exception when others then if sqlerrm='Completed recognition and applicable effective date required' then rejected:=true;else raise;end if;end;
  if not rejected then raise exception 'Scheduled-only activation not blocked';end if;
  perform nimena_v2.record_test_recognition(h,1,'invested',current_date,'FIXTURE-INVESTITURE','Fictional completed event',true);
  rejected:=false;begin perform nimena_v2.activate_test_member(h,1,current_date,true,'Rollback premature activation',true);exception when others then if sqlerrm='Accepted nominee account link required' then rejected:=true;else raise;end if;end;
  if not rejected then raise exception 'Unlinked nominee activation not blocked';end if;
  perform nimena_v2.request_honorary_account(h,1,(select email from auth.users where id=candidate),'FIXTURE-IDENTITY-MATCH',true);
  perform set_config('request.jwt.claim.sub',wrong_user::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',wrong_user,'aal','aal2')::text,true);
  rejected:=false;begin perform nimena_v2.accept_honorary_account(h,1,true);exception when others then if sqlerrm='Current independent invitation required' then rejected:=true;else raise;end if;end;
  if not rejected then raise exception 'Wrong nominee accepted';end if;
  perform set_config('request.jwt.claim.sub',candidate::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',candidate,'aal','aal2')::text,true);
  if jsonb_array_length(nimena_v2.honorary_account_invitations())<>1 then raise exception 'Nominee invitation unavailable';end if;
  perform nimena_v2.accept_honorary_account(h,1,true);
  perform set_config('request.jwt.claim.sub',sec::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',sec,'aal','aal2')::text,true);
  num:=nimena_v2.activate_test_member(h,1,current_date,true,'Synthetic activation — rolled back',true);
  if num not like 'TEST-V2-%' or not exists(select 1 from nimena_v2.register where case_id=h and user_id=candidate and grade='honorary') then raise exception 'Honorary test register activation failed';end if;
  -- Paystack database contract: no provider called, no payment made, no receipt issued.
  insert into nimena_v2.cases(applicant_id,initiator_id,grade,route,intake) values(applicant,applicant,'graduate','GM1','application') returning id into pay_case;
  insert into nimena_v2.versions(case_id,version,snapshot) values(pay_case,1,'{}');
  perform set_config('request.jwt.claim.sub',applicant::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',applicant,'aal','aal2')::text,true);
  p:=nimena_v2.paystack_test_reserve(pay_case,1);ref:=p->>'reference';
  if ref is null or (nimena_v2.paystack_test_reserve(pay_case,1)->>'reference') is distinct from ref then raise exception 'Duplicate reservation';end if;
  rejected:=false;begin perform nimena_v2.paystack_test_record(ref,'90000000000000000001',1,'NGN','test','wrong@example.invalid','success',now());exception when others then if sqlerrm='Payment verification mismatch' then rejected:=true;else raise;end if;end;
  if not rejected then raise exception 'Mismatched transaction not blocked';end if;
  if nimena_v2.paystack_test_record(ref,'90000000000000000001',(p->>'amount_kobo')::bigint,'NGN','test','failed',p->>'email',now()) then raise exception 'Failed payment verified';end if;
  if not nimena_v2.paystack_test_record(ref,'90000000000000000001',(p->>'amount_kobo')::bigint,'NGN','test','success',p->>'email',now()) then raise exception 'Mock verified transaction not recorded';end if;
  if not nimena_v2.paystack_test_record(ref,'90000000000000000001',(p->>'amount_kobo')::bigint,'NGN','test','success',p->>'email',now()) then raise exception 'Idempotency check failed';end if;
  perform nimena_v2.paystack_test_record(ref,'90000000000000000001',(p->>'amount_kobo')::bigint,'NGN','test','reversed',p->>'email',now());
  if (select state from nimena_v2.paystack_test_payments where reference=ref)<>'reversed' then raise exception 'Reversal failed';end if;
  if exists(select 1 from nimena_v2.clearances where case_id=pay_case) then raise exception 'Sandbox transaction created real clearance';end if;
  raise exception using errcode='P9001',message='ROLLBACK_FIXTURE_SUCCESS';
 exception when sqlstate 'P9001' then
  if sqlerrm<>'ROLLBACK_FIXTURE_SUCCESS' then raise;end if;
  perform set_config('nimena.test.integration','PASS: 11 temporary accounts; Honorary Council-led path through activation; missing evidence/funding/recognition/consent and wrong-recipient holds; Paystack database contract tests; fixture rolled back',true);
 end;
 if exists(select 1 from auth.users where id in (select value::uuid from jsonb_each_text(ids))) or exists(select 1 from nimena_v2.cases where id in (h,pay_case)) then raise exception 'Fixture rollback failed';end if;
end $test$;
select current_setting('nimena.test.integration',true) as result;
