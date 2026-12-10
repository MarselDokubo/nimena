CREATE OR REPLACE FUNCTION nimena_v2.test_receipt(p_reference text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=nimena_v2.verified_actor(); f nimena_v2.case_fee_test_invoices%rowtype;s nimena_v2.subscription_test_invoices%rowtype;c nimena_v2.cases%rowtype;staff boolean; applicant_name text;
begin
 if p_reference ~ '^NIMFEETEST-[a-f0-9]{32}$' then
 select * into f from nimena_v2.case_fee_test_invoices where reference=p_reference and state='verified';
 if not found then return null;end if;
 select * into c from nimena_v2.cases where id=f.case_id;
 if not found or not c.test_only or (f.payer_id<>actor and not nimena_v2.can_finance_case(c.id,c.version)) then return null;end if;
 select nullif(btrim(v.snapshot->>'full_name'),'') into applicant_name from nimena_v2.versions v where v.case_id=c.id and v.version=f.case_version;
 return jsonb_build_object('applicant_name',applicant_name,'payer_email',f.payer_email,'reference',f.reference,'receipt',f.receipt_reference,'amount_kobo',f.amount_kobo,'currency',f.currency,'grade',f.grade,'description',case when f.fee_code='PROVISIONAL_UPGRADE' then 'Membership upgrade' when f.kind='application' then 'Application assessment' else 'Admission' end,'case_reference',c.reference,'paid_at',f.paid_at);
 elsif p_reference ~ '^NIMSUBTEST-[a-f0-9]{32}$' then
 if auth.jwt()->>'aal' is distinct from 'aal2' then return null;end if;
 select * into s from nimena_v2.subscription_test_invoices where reference=p_reference and state='verified';
 if not found then return null;end if;
 staff:=nimena_v2.honorary_staff(actor,'finance') or nimena_v2.honorary_staff(actor,'auditor');
 if s.user_id<>actor and not staff then return null;end if;
 select nullif(btrim(v.snapshot->>'full_name'),'') into applicant_name from nimena_v2.cases sc join nimena_v2.versions v on v.case_id=sc.id and v.version=sc.version where sc.id=s.case_id and sc.applicant_id=s.user_id;
 return jsonb_build_object('applicant_name',applicant_name,'payer_email',s.payer_email,'reference',s.reference,'receipt',s.receipt_reference,'amount_kobo',s.amount_kobo,'currency',s.currency,'grade',s.grade,'description','Annual subscription','membership_number',s.membership_number,'period_start',s.period_start,'period_end',s.period_end,'paid_at',s.paid_at);
 end if;
 return null;
end $function$
;
notify pgrst,'reload schema';