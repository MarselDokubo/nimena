-- Atomic batch of individual audited assessments; no changes to eligibility or forwarding.
create or replace function public.v2_assess_test_documents(p_case uuid,p_version integer,p_assessments jsonb,p_conflict_free boolean)
returns integer language plpgsql security invoker set search_path='' as $$
declare item jsonb; eid uuid; seen uuid[]:=array[]::uuid[]; n integer:=0;
begin
 if p_conflict_free is distinct from true or p_assessments is null or jsonb_typeof(p_assessments) is distinct from 'array' then raise exception 'Review declaration and assessments required'; end if;
 if jsonb_array_length(p_assessments) not between 1 and 100 then raise exception 'Select 1 to 100 assessments'; end if;
 for item in select value from jsonb_array_elements(p_assessments) loop
   if jsonb_typeof(item) is distinct from 'object' or jsonb_typeof(item->'evidence_id') is distinct from 'string' or jsonb_typeof(item->'outcome') is distinct from 'string' or jsonb_typeof(item->'note') is distinct from 'string' then raise exception 'Invalid assessment'; end if;
   eid:=(item->>'evidence_id')::uuid;
   if eid=any(seen) or item->>'outcome' not in ('accepted_for_test','needs_information') or length(btrim(item->>'note')) not between 3 and 2000 then raise exception 'Duplicate or incomplete assessment'; end if;
   seen:=array_append(seen,eid);
   perform nimena_v2.assess_test_document(p_case,p_version,eid,item->>'outcome',item->>'note',p_conflict_free);
   n:=n+1;
 end loop;
 return n;
end $$;
revoke all on function public.v2_assess_test_documents(uuid,integer,jsonb,boolean) from public,anon,service_role;
grant execute on function public.v2_assess_test_documents(uuid,integer,jsonb,boolean) to authenticated;
notify pgrst,'reload schema';
