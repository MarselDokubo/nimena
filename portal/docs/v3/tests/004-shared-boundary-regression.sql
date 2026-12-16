-- Run inside rollback-only transaction with 001-004 installed.
do $$declare u uuid; f uuid:=gen_random_uuid(); denied boolean; begin
select user_id into u from nimena_v2.test_access where enabled limit 1;
if u is null then raise exception 'No V2 actor for boundary test';end if;
perform set_config('request.jwt.claim.sub',u::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'aal','aal2')::text,true);
denied:=false;begin perform public.v3_isolated_workspace('catalog','{}');exception when insufficient_privilege then denied:=true;end if;if not denied then raise exception 'V2 actor access';end if;
denied:=false;begin insert into nimena_v3_config.actors values(u,'applicant',true);exception when insufficient_privilege then denied:=true;end if;if not denied then raise exception 'V2 enrollment';end if;
insert into auth.users(id,email,email_confirmed_at,raw_app_meta_data,raw_user_meta_data) values(f,'shared-fixture-'||f||'@example.invalid',now(),'{}','{}');
denied:=false;begin insert into nimena_v3_config.actors values(f,'applicant',true);exception when insufficient_privilege then denied:=true;end if;if not denied then raise exception 'legacy applicant enrollment';end if;
update public.user_roles set revoked_at=now() where user_id=f;
insert into nimena_v3_config.actors values(f,'applicant',true);
denied:=false;begin update public.user_roles set revoked_at=null where user_id=f;exception when insufficient_privilege then denied:=true;end if;if not denied then raise exception 'legacy regrant';end if;
denied:=false;begin insert into nimena_v2.test_access values(f,true);exception when insufficient_privilege then denied:=true;end if;if not denied then raise exception 'V2 regrant';end if;
perform set_config('request.jwt.claim.sub',f::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',f,'aal','aal2')::text,true);
if not nimena_v3_config.is_v3_identity() then raise exception 'identity missing';end if;
denied:=false;begin perform nimena_v2.verified_actor();exception when others then denied:=true;end if;if not denied then raise exception 'V2 verified actor bypass';end if;
if has_function_privilege('authenticated','nimena_v3_config.phase3(text,jsonb)','EXECUTE') or has_function_privilege('authenticated','nimena_v3_config.dispatch(text,jsonb)','EXECUTE') or has_function_privilege('service_role','public.v3_mail_claim(uuid,text[])','EXECUTE') then raise exception 'unsafe grant';end if;
if exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='nimena_v3_config' and c.relkind='r' and (not c.relrowsecurity or has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE') or has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE'))) then raise exception 'table access';end if;
end$$;
set local role authenticated;
do $$begin
 if not nimena_v3_config.is_v3_identity() then raise exception 'identity under authenticated';end if;
 if exists(select 1 from public.membership_grades) or exists(select 1 from public.application_drafts) or exists(select 1 from storage.objects) then raise exception 'legacy RLS isolation';end if;
 if public.v3_isolated_workspace('catalog','{}')->>'role' <> 'applicant' then raise exception 'authenticated V3 catalog';end if;
end$$;
reset role;
