do $$
declare a uuid:=gen_random_uuid(); v uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); cid uuid; eid uuid; bid uuid; r jsonb; bad boolean; base jsonb; n int:=0;
begin
insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data,raw_user_meta_data) values(a,'v3a-'||a||'@example.invalid',now(),'{}','{}'),(v,'v3v-'||v||'@example.invalid',now(),'{}','{}'),(b,'v3b-'||b||'@example.invalid',now(),'{}','{}');
-- Shared mode: revoke only the automatically granted legacy roles of these fresh rollback fixtures.
if to_regprocedure('nimena_v3_config.shared_dispatch(text,jsonb)') is not null then update public.user_roles set revoked_at=now() where user_id in (a,v,b);end if;
insert into nimena_v3_config.actors values(a,'applicant',true),(v,'reviewer',true),(b,'benefactor',true);
perform set_config('request.jwt.claim.sub',a::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'aal','aal1')::text,true);
r:=public.v3_isolated_workspace('create','{"grade":"graduate","route":"GM1"}');cid:=(r->>'id')::uuid;
r:=public.v3_isolated_workspace('ready',jsonb_build_object('case_id',cid,'revision',1,'payload','{"name":"Demo","contact":"Demo","declaration":"accepted","award":"Demo","discipline":"Demo","institution":"Demo","completion":"Demo","development":"Demo","qualification":"Demo"}'::jsonb));
if r->'case'->>'state'<>'test_ready' then raise exception 'ready';end if;n:=n+1;
base:=jsonb_build_object('case_id',cid,'revision',2);
r:=public.v3_isolated_workspace('detail',base);if not exists(select 1 from jsonb_array_elements(r->'tariffs') x where x->>'charge_code'='A003' and (x->>'amount_minor')::int=750000 and x->>'enabled'='false') then raise exception 'tariff';end if;n:=n+1;
r:=public.v3_isolated_workspace('evidence_add',base||'{"criterion":"qualification","reference":"DEMO1","issuer":"Demo","source_dates":"2025","provenance":"fictional external reference","classification":"restricted","related_record":"qualification","original_filename":"demo.pdf"}'::jsonb);eid:=(r->>'id')::uuid;if eid is null then raise exception 'evidence';end if;n:=n+1;
r:=public.v3_isolated_workspace('request_benefactor',base||jsonb_build_object('email','v3b-'||b||'@example.invalid','purpose','application','limit_kobo',750000,'consent','yes'));bid:=(r->>'id')::uuid;
if not exists(select 1 from nimena_v3_config.invitation_delivery where request_id=bid and state='queued') then raise exception 'outbox';end if;n:=n+1;
r:=nimena_v3_config.mail_claim(bid,array['wrong@example.invalid']);if r is not null then raise exception 'allowlist';end if;n:=n+1;
r:=nimena_v3_config.mail_claim(bid,array['v3b-'||b||'@example.invalid']);if r->>'id' is distinct from bid::text then raise exception 'claim';end if;n:=n+1;
r:=nimena_v3_config.mail_claim(bid,array['v3b-'||b||'@example.invalid']);if r is not null then raise exception 'duplicate claim';end if;n:=n+1;
perform nimena_v3_config.mail_finish(bid,null);if not exists(select 1 from nimena_v3_config.invitation_delivery where request_id=bid and state='delivery_unknown') then raise exception 'unknown';end if;n:=n+1;
insert into nimena_v3_config.reviewer_assignments values(cid,v,true);insert into nimena_v3_config.reviewer_offices values(v,'board',true);
perform set_config('request.jwt.claim.sub',v::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',v,'aal','aal2')::text,true);
bad:=false;begin perform public.v3_isolated_workspace('detail',base);exception when insufficient_privilege then bad:=true;end;if not bad then raise exception 'wrong office';end if;n:=n+1;
update nimena_v3_config.reviewer_offices set body='committee' where user_id=v;
base:=base||jsonb_build_object('evidence_id',eid,'conflict_free','yes','method','Fictional method','reason','Fictional reason','criterion','qualification');
bad:=false;begin perform public.v3_isolated_workspace('professional_finding',base||'{"finding":"M"}'::jsonb);exception when others then bad:=true;end;if not bad then raise exception 'unverified M';end if;n:=n+1;
bad:=false;begin perform public.v3_isolated_workspace('professional_finding',base||'{"finding":"NA"}'::jsonb);exception when others then bad:=true;end;if not bad then raise exception 'mandatory NA';end if;n:=n+1;
r:=public.v3_isolated_workspace('evidence_review',base||'{"status":"verified_accepted","authenticity":"fixture","validity":"fixture","level_relevance":"fixture","acceptance":"fixture"}'::jsonb);if r->>'id' is null then raise exception 'verification';end if;n:=n+1;
r:=public.v3_isolated_workspace('professional_finding',base||'{"finding":"M"}'::jsonb);if r->>'id' is null then raise exception 'finding';end if;n:=n+1;
if has_function_privilege('authenticated','nimena_v3_config.dispatch(text,jsonb)','EXECUTE') or has_function_privilege('authenticated','public.v3_mail_claim(uuid,text[])','EXECUTE') or has_table_privilege('authenticated','nimena_v3_config.evidence_items','SELECT') then raise exception 'permissions';end if;n:=n+1;
if n<>14 then raise exception 'count';end if;
end$$;