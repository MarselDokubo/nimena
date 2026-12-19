-- Repair receipt reference concatenation; expose delivery state to Finance without exposing addresses.
do $fix$
declare d text:=pg_get_functiondef('public.v3_renewal_test_workspace(text,uuid,text)'::regprocedure);
begin
 if position('''R-''+att.reference' in d)=0 then raise exception 'Expected receipt expression missing';end if;
 d:=replace(d,'''R-''+att.reference','''R-''||att.reference');
 d:=replace(d,'coalesce(a.state,''outstanding'') as state,a.reference,a.paid_at,','coalesce(a.state,''outstanding'') as state,a.reference,a.paid_at, (select coalesce(jsonb_agg(jsonb_build_object(''kind'',m.kind,''state'',m.state,''attempts'',m.attempts) order by m.created_at),''[]''::jsonb) from nimena_v3_config.renewal_test_mail m where m.invoice_id=i.id) as mail,');
 execute d;
end $fix$;
