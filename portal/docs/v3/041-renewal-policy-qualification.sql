-- Qualify classification register alias to avoid PL/pgSQL record ambiguity.
do $fix$
declare d text:=pg_get_functiondef('public.v3_renewal_policy_test(text,jsonb)'::regprocedure);
begin
 d:=replace(d,'''membership_number'',r.membership_number) order by x.created_at desc','''membership_number'',reg.membership_number) order by x.created_at desc');
 d:=replace(d,'join nimena_v3_config.test_register r on r.user_id=x.user_id','join nimena_v3_config.test_register reg on reg.user_id=x.user_id');
 execute d;
end $fix$;
