-- Staged migration. Apply after 009 and regression-test before release.
begin;
alter function nimena_v3_config.validate_intake(text,jsonb,boolean) rename to validate_intake_base_008;
create function nimena_v3_config.validate_intake(p_route text,p_payload jsonb,p_complete boolean)
returns text[] language plpgsql stable set search_path='' as $$
declare
 schema_map constant jsonb:='{"qualification_records":{"institution":200,"qualification":150,"discipline":150,"award_year":4,"status":20},"experience_records":{"employer":200,"position":150,"practice_type":60,"start_date":10,"end_date":10,"current":0,"responsibilities":1500,"projects":1000},"professional_memberships":{"body":200,"grade":200,"number":200,"effective_date":10},"engineering_registrations":{"council":200,"number":200},"maritime_credentials":{"authority":200,"level":200,"number":200,"stcw":200,"issued_date":10,"expiry_date":10},"sea_service_records":{"vessel":200,"vessel_type":200,"rank":200,"start_date":10,"end_date":10,"engine_power":200,"duties":1000},"publication_records":{"title":500,"authors":500,"outlet":500,"publication_date":10,"citation":1000,"evidence":1000},"agm_attendance_records":{"event":500,"attendance_date":10,"evidence":1000},"institutional_service_records":{"activity":500,"role":200,"start_date":10,"end_date":10,"contribution":1500,"evidence":1000}}'::jsonb;
 optional_map constant jsonb:='{"qualification_records":["award_year"],"experience_records":["end_date","projects"],"professional_memberships":[],"engineering_registrations":[],"maritime_credentials":["expiry_date"],"sea_service_records":[],"publication_records":[],"agm_attendance_records":[],"institutional_service_records":["end_date"]}'::jsonb;
 errors text[]; k text; f text; raw text; v text; row_data jsonb; rows_data jsonb; spec jsonb; max_len integer; i integer; dt date; seen text[]; identity text;
begin
 if p_payload is null or jsonb_typeof(p_payload)<>'object' or octet_length(p_payload::text)>100000 then return array['Invalid payload'];end if;
 errors:=nimena_v3_config.validate_intake_base_008(p_route,p_payload-array(select jsonb_object_keys(schema_map)),p_complete);
 for k in select jsonb_object_keys(schema_map) loop
  if not p_payload?k then continue;end if;
  if p_route in ('individual','council') or (k in ('maritime_credentials','sea_service_records') and p_route not in ('GM2','CM3')) or (k in ('publication_records','agm_attendance_records','institutional_service_records') and p_route<>'F1') then errors:=array_append(errors,'Record group not applicable: '||k);continue;end if;
  if jsonb_typeof(p_payload->k)<>'string' then errors:=array_append(errors,'Invalid record group: '||k);continue;end if;
  raw:=p_payload->>k;if length(raw)>40000 then errors:=array_append(errors,'Record group too long: '||k);continue;end if;
  begin rows_data:=raw::jsonb;exception when others then errors:=array_append(errors,'Invalid JSON: '||k);continue;end;
  if jsonb_typeof(rows_data)<>'array' then errors:=array_append(errors,'Expected records array: '||k);continue;end if;
  if jsonb_array_length(rows_data)>30 then errors:=array_append(errors,'Maximum 30 records: '||k);continue;end if;
  spec:=schema_map->k;i:=0;seen:='{}';
  for row_data in select value from jsonb_array_elements(rows_data) loop
   i:=i+1;
   if jsonb_typeof(row_data)<>'object' then errors:=array_append(errors,'Invalid record: '||k||' '||i);continue;end if;
   if exists(select 1 from jsonb_object_keys(row_data) as keys(key) where not spec?keys.key and not(k='qualification_records' and keys.key='catalog_review_fields')) then errors:=array_append(errors,'Unknown record field: '||k||' '||i);end if;
   if k='qualification_records' and row_data?'catalog_review_fields' then
    if jsonb_typeof(row_data->'catalog_review_fields')<>'array' then errors:=array_append(errors,'Invalid catalogue review fields');
    elsif exists(select 1 from jsonb_array_elements(row_data->'catalog_review_fields') as a(value) where jsonb_typeof(a.value)<>'string' or a.value#>>'{}' not in ('institution','qualification','discipline')) then errors:=array_append(errors,'Invalid catalogue review fields');end if;
   end if;
   for f,max_len in select key,value::integer from jsonb_each_text(spec) loop
    if max_len=0 then
     if jsonb_typeof(row_data->f) is distinct from 'boolean' then errors:=array_append(errors,'Invalid boolean: '||k||' '||i);end if;continue;
    end if;
    if jsonb_typeof(row_data->f) is distinct from 'string' then errors:=array_append(errors,'Invalid field: '||k||' '||i||' '||f);continue;end if;
    v:=row_data->>f;
    if length(v)>max_len then errors:=array_append(errors,'Record field too long: '||k||' '||i||' '||f);end if;
    if btrim(v)='' then
     if p_complete and not ((optional_map->k)?f) then errors:=array_append(errors,'Incomplete record: '||k||' '||i||' '||f);end if;continue;
    end if;
    if right(f,5)='_date' then
     begin
      if v!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'invalid date';end if;
      dt:=v::date;if dt<date '1900-01-01' or (f<>'expiry_date' and dt>current_date) then raise exception 'invalid date';end if;
     exception when others then errors:=array_append(errors,'Invalid date: '||k||' '||i||' '||f);end;
    end if;
   end loop;
   if k in ('publication_records','agm_attendance_records') then
    if k='publication_records' then identity:=lower(regexp_replace(btrim(row_data->>'title'),'[[:space:]]+',' ','g'))||'|'||(row_data->>'publication_date');
    else identity:=lower(regexp_replace(btrim(row_data->>'event'),'[[:space:]]+',' ','g'))||'|'||(row_data->>'attendance_date');end if;
    if identity is not null and identity not like '|%' and identity not like '%|' then if identity=any(seen) then errors:=array_append(errors,'Duplicate record: '||k);end if;seen:=array_append(seen,identity);end if;
   end if;
   if k='institutional_service_records' and coalesce(row_data->>'end_date','')<>'' and coalesce(row_data->>'start_date','')<>'' and row_data->>'end_date'<row_data->>'start_date' then errors:=array_append(errors,'Invalid institutional service dates');end if;
   if k='qualification_records' then
    if coalesce(row_data->>'status','')<>'' and row_data->>'status' not in ('awarded','in_progress') then errors:=array_append(errors,'Invalid qualification status');end if;
    if row_data->>'status'='awarded' and (p_complete or coalesce(row_data->>'award_year','')<>'') then
     begin if coalesce(row_data->>'award_year','')!~'^[0-9]{4}$' or (row_data->>'award_year')::int not between 1900 and extract(year from current_date)::int then raise exception 'invalid year';end if;
     exception when others then errors:=array_append(errors,'Invalid qualification award year');end;
    end if;
    if row_data->>'status'='in_progress' and coalesce(row_data->>'award_year','')<>'' then errors:=array_append(errors,'In-progress qualification has an award year');end if;
   elsif k='experience_records' then
    if coalesce(row_data->>'practice_type','')<>'' and row_data->>'practice_type' not in ('Shore-based','Seagoing','Offshore','Shipyard / dry dock','Internship / cadetship','Other') then errors:=array_append(errors,'Invalid practice type');end if;
    if (row_data->'current'='true'::jsonb and coalesce(row_data->>'end_date','')<>'') or (row_data->'current'='false'::jsonb and p_complete and coalesce(row_data->>'end_date','')='') or (coalesce(row_data->>'start_date','')<>'' and coalesce(row_data->>'end_date','')<>'' and row_data->>'end_date'<row_data->>'start_date') then errors:=array_append(errors,'Invalid employment date range');end if;
   elsif k='sea_service_records' then
    if coalesce(row_data->>'start_date','')<>'' and coalesce(row_data->>'end_date','')<>'' and row_data->>'end_date'<row_data->>'start_date' then errors:=array_append(errors,'Invalid sea-service date range');end if;
    if coalesce(row_data->>'engine_power','')<>'' then
     begin if row_data->>'engine_power'!~'^[0-9]+(\.[0-9]+)?$' or (row_data->>'engine_power')::numeric<=0 then raise exception 'invalid power';end if;
     exception when others then errors:=array_append(errors,'Invalid engine power');end;
    end if;
   elsif k='maritime_credentials' and coalesce(row_data->>'issued_date','')<>'' and coalesce(row_data->>'expiry_date','')<>'' and row_data->>'expiry_date'<row_data->>'issued_date' then errors:=array_append(errors,'Certificate expiry precedes issue');end if;
  end loop;
 end loop;
 return errors;
end$$;
revoke all on function nimena_v3_config.validate_intake(text,jsonb,boolean),nimena_v3_config.validate_intake_base_008(text,jsonb,boolean) from public,anon,authenticated,service_role;
commit;
