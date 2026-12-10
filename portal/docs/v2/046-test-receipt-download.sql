
create function nimena_v2.test_receipt(p_reference text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); f nimena_v2.case_fee_test_invoices%rowtype;s nimena_v2.subscription_test_invoices%rowtype;c nimena_v2.cases%rowtype;staff boolean;
begin
 if p_reference ~ '^NIMFEETEST-[a-f0-9]{32}$' then
 select * into f from nimena_v2.case_fee_test_invoices where reference=p_reference and state='verified';
 if not found then return null;end if;
 select * into c from nimena_v2.cases where id=f.case_id;
 if not found or not c.test_only or (f.payer_id<>actor and not nimena_v2.can_finance_case(c.id,c.version)) then return null;end if;
 return jsonb_build_object('reference',f.reference,'receipt',f.receipt_reference,'amount_kobo',f.amount_kobo,'currency',f.currency,'grade',f.grade,'description',case when f.fee_code='PROVISIONAL_UPGRADE' then 'Membership upgrade' when f.kind='application' then 'Application assessment' else 'Admission' end,'case_reference',c.reference,'paid_at',f.paid_at);
 elsif p_reference ~ '^NIMSUBTEST-[a-f0-9]{32}$' then
 if auth.jwt()->>'aal' is distinct from 'aal2' then return null;end if;
 select * into s from nimena_v2.subscription_test_invoices where reference=p_reference and state='verified';
 if not found then return null;end if;
 staff:=nimena_v2.honorary_staff(actor,'finance') or nimena_v2.honorary_staff(actor,'auditor');
 if s.user_id<>actor and not staff then return null;end if;
 return jsonb_build_object('reference',s.reference,'receipt',s.receipt_reference,'amount_kobo',s.amount_kobo,'currency',s.currency,'grade',s.grade,'description','Annual subscription','membership_number',s.membership_number,'period_start',s.period_start,'period_end',s.period_end,'paid_at',s.paid_at);
 end if;
 return null;
end $$;
create function public.v2_test_receipt(p_reference text) returns jsonb language sql stable security invoker set search_path='' as $$select nimena_v2.test_receipt(p_reference)$$;
revoke all on function nimena_v2.test_receipt(text),public.v2_test_receipt(text) from public,anon,authenticated;
grant execute on function nimena_v2.test_receipt(text),public.v2_test_receipt(text) to authenticated;
notify pgrst,'reload schema';