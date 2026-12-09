
-- Certificate preparation only: retain the existing secure-signing release block.
create function nimena_v2.certificate_workspace(p_office text) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor();
begin
 if p_office not in ('committee','secretariat','national_chair') or auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v2.honorary_staff(actor,p_office) then raise exception 'Current authorized office MFA required';end if;
 return jsonb_build_object('office',p_office,'signing_enabled',false,
 'templates',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'grade',t.grade,'version',t.version,'wording',t.wording,'approved',t.approved_at is not null,'assets_ready',t.logo_digest is not null and t.accent_hex is not null and t.signature_green_hex is not null and t.font_manifest is not null) order by t.grade,t.version desc) from nimena_v2.certificate_templates t),'[]'::jsonb),
 'cases',case when p_office='secretariat' then coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'reference',c.reference,'grade',c.grade,'name',v.snapshot->>'full_name') order by c.reference) from nimena_v2.cases c join nimena_v2.versions v on v.case_id=c.id and v.version=c.version join nimena_v2.register m on m.case_id=c.id and m.grade=c.grade where c.stage='active' and c.test_only and nimena_v2.can_review_case(c.id,c.version,'secretariat')),'[]'::jsonb) else '[]'::jsonb end,
 'drafts',case when p_office in ('secretariat','national_chair') then coalesce((select jsonb_agg(jsonb_build_object('id',z.id,'case_reference',c.reference,'version',z.version,'state',z.state,'register_snapshot',z.register_snapshot,'content_digest',z.content_digest,'rendered',z.draft_object is not null) order by c.reference,z.version desc) from nimena_v2.certificates z join nimena_v2.cases c on c.id=z.case_id where c.stage='active' and c.test_only and nimena_v2.can_review_case(c.id,c.version,p_office)),'[]'::jsonb) else '[]'::jsonb end);
end $$;
create function nimena_v2.certificate_wording_test(p_grade text,p_version integer,p_wording text) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); result_id uuid;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v2.honorary_staff(actor,'committee') or p_grade not in ('student','graduate','associate','corporate','fellow','honorary') or p_version is null or p_version<1 then raise exception 'Current appointed Committee MFA and valid template version required';end if;
 result_id:=nimena_v2.submit_certificate_wording(p_grade,p_version,p_wording);
 insert into nimena_v2.operations_audit(actor_id,action,details) values(actor,'certificate_wording_submitted',jsonb_build_object('template_id',result_id,'grade',p_grade,'version',p_version,'test_only',true));
 return result_id;
end $$;
create function nimena_v2.certificate_prepare_test(p_case uuid,p_template uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=nimena_v2.verified_actor(); c nimena_v2.cases%rowtype; result_id uuid;
begin
 if auth.jwt()->>'aal' is distinct from 'aal2' or not nimena_v2.honorary_staff(actor,'secretariat') then raise exception 'Current assigned Secretariat MFA required';end if;
 select * into c from nimena_v2.cases where id=p_case for update;
 if not found or c.stage<>'active' or not c.test_only or not nimena_v2.can_review_case(c.id,c.version,'secretariat') then raise exception 'Current activated assigned test case required';end if;
 select id into result_id from nimena_v2.certificates where case_id=c.id and template_id=p_template and state='draft' order by version desc limit 1;
 if found then return result_id;end if;
 result_id:=nimena_v2.prepare_certificate(c.id,p_template);
 insert into nimena_v2.operations_audit(actor_id,action,details) values(actor,'certificate_draft_record_prepared',jsonb_build_object('certificate_id',result_id,'case_id',c.id,'test_only',true));
 return result_id;
end $$;
create function public.v2_certificate_workspace(p_office text) returns jsonb language sql stable security invoker set search_path='' as $$ select nimena_v2.certificate_workspace(p_office) $$;
create function public.v2_certificate_wording_test(p_grade text,p_version integer,p_wording text) returns uuid language sql security invoker set search_path='' as $$ select nimena_v2.certificate_wording_test(p_grade,p_version,p_wording) $$;
create function public.v2_certificate_prepare_test(p_case uuid,p_template uuid) returns uuid language sql security invoker set search_path='' as $$ select nimena_v2.certificate_prepare_test(p_case,p_template) $$;
revoke all on function nimena_v2.certificate_workspace(text),public.v2_certificate_workspace(text),nimena_v2.certificate_wording_test(text,integer,text),public.v2_certificate_wording_test(text,integer,text),nimena_v2.certificate_prepare_test(uuid,uuid),public.v2_certificate_prepare_test(uuid,uuid) from public,anon,authenticated;
grant execute on function nimena_v2.certificate_workspace(text),public.v2_certificate_workspace(text),nimena_v2.certificate_wording_test(text,integer,text),public.v2_certificate_wording_test(text,integer,text),nimena_v2.certificate_prepare_test(uuid,uuid),public.v2_certificate_prepare_test(uuid,uuid) to authenticated;
notify pgrst,'reload schema';
