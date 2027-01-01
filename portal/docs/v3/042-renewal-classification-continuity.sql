
-- Do not silently reset a previously approved reduced/overseas category to domestic.
-- Current-year correction requests are allowed before invoice issue, as well as next-year requests.
do $fix$
declare d text:=pg_get_functiondef('nimena_v3_config.generate_renewal_tests(date,uuid)'::regprocedure);
begin
 if position('on conflict(user_id,period_start) do nothing' in d)=0 then raise exception 'Unexpected renewal generator';end if;
 d:=replace(d,'on conflict(user_id,period_start) do nothing',
 'and (x.id is not null or coalesce((select prev.category from nimena_v3_config.renewal_classification_tests prev where prev.user_id=r.user_id and prev.state=''approved'' and prev.period_start<p_period order by prev.period_start desc limit 1),''domestic'')=''domestic'')
 on conflict(user_id,period_start) do nothing');
 execute d;
end $fix$;
do $fix$
declare d text:=pg_get_functiondef('public.v3_renewal_policy_test(text,jsonb)'::regprocedure);
begin
 d:=replace(d,'''next_period'',yr,''next_invoice_exists''','''next_period'',yr,''current_period'',nimena_v3_config.renewal_cycle(today),''current_invoice_exists'',exists(select 1 from nimena_v3_config.renewal_test_invoices where user_id=uid and period_start=nimena_v3_config.renewal_cycle(today)),''next_invoice_exists''');
 d:=replace(d,'cat:=p->>''category'';evidence:=btrim(p->>''evidence_reference'');','cat:=p->>''category'';evidence:=btrim(p->>''evidence_reference'');
 if nullif(p->>''period_start'','''') is not null then
  if (p->>''period_start'')::date not in (yr,nimena_v3_config.renewal_cycle(today)) then return null;end if;
  yr:=(p->>''period_start'')::date;
 end if;');
 execute d;
end $fix$;
