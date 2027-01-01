do $test$
declare u uuid:=gen_random_uuid();c uuid:=gen_random_uuid();e uuid:=gen_random_uuid();path text;checks int:=0;
begin
 begin
 insert into auth.users(id,email,email_confirmed_at,aud,role,created_at,updated_at) values(u,'demo-regression-'||u::text||'@example.invalid',now(),'authenticated','authenticated',now(),now());
 insert into nimena_v2.test_access(user_id,enabled) values(u,true) on conflict(user_id) do update set enabled=true;
 insert into nimena_v2.cases(id,applicant_id,initiator_id,grade,route,intake,stage,test_only) values(c,u,u,'graduate','GM1','application','draft',true);
 insert into nimena_v2.versions(case_id,version,snapshot) values(c,1,'{}');
 path:=u::text||'/'||c::text||'/academic/'||gen_random_uuid()::text||'_SYSTEM_DEMO.pdf';
 insert into storage.objects(bucket_id,name,metadata) values('nimena-v2-evidence',path,'{"size":100,"mimetype":"application/pdf"}');
 insert into nimena_v2.evidence(id,case_id,version,category,object_path,scan_state) values(e,c,1,'academic',path,'pending');
 if nimena_v2.is_generated_demo_evidence(e) then raise exception 'Filename alone must not establish specimen provenance';end if;checks:=checks+1;
 if nimena_v2.register_generated_demo_file(c,gen_random_uuid(),path,'academic') then raise exception 'Mismatched owner accepted';end if;checks:=checks+1;
 if not nimena_v2.register_generated_demo_file(c,u,path,'academic') then raise exception 'Controlled specimen registration failed';end if;checks:=checks+1;
 if not nimena_v2.is_generated_demo_evidence(e) then raise exception 'Registered specimen missing';end if;checks:=checks+1;
 if exists(select 1 from nimena_v2.evidence where id=e and (scan_state<>'pending' or verified_at is not null or sha256 is not null)) then raise exception 'Specimen incorrectly cleared';end if;checks:=checks+1;
 if nimena_v2.register_generated_demo_file(c,u,path,'academic') then raise exception 'Duplicate registry entry accepted';end if;checks:=checks+1;
 raise exception using errcode='P9001',message='DEMO_ROLLBACK_SUCCESS';
 exception when sqlstate 'P9001' then
 if sqlerrm<>'DEMO_ROLLBACK_SUCCESS' then raise;end if;
 perform set_config('nimena.test.demo',checks::text,true);
 end;
 if exists(select 1 from nimena_v2.generated_demo_files where case_id=c) then raise exception 'Fixture rollback failed';end if;
end $test$;
select current_setting('nimena.test.demo',true) as passed_checks,(select count(*) from nimena_v2.generated_demo_files) as retained_specimens;