-- V3 only: additive identity payload format, no rewrite of existing cases or snapshots.
CREATE OR REPLACE FUNCTION nimena_v3_config.validate_intake(p_route text, p_payload jsonb, p_complete boolean)
 RETURNS text[]
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare errors text[]:='{}'; k text; f record; structured boolean; expected_name text; actor_email text; birth date;
begin
 if p_payload is null or jsonb_typeof(p_payload)<>'object' or octet_length(p_payload::text)>100000 then return array['Invalid payload']; end if;
 if not exists(select 1 from nimena_v3_config.route_fields where rule_version='AGM-2026-12-12-v1' and route_code=p_route) then return array['Unknown route']; end if;
 for k in select jsonb_object_keys(p_payload) loop
 if k not in ('name','contact','declaration','first_name','surname','other_names','title','birth_date','sex','country_origin','country_residence','address','city','state_province','phone','email','name_order','name_confirmed','identity_schema','funding_preference') and not exists(select 1 from nimena_v3_config.route_fields where rule_version='AGM-2026-12-12-v1' and route_code=p_route and field_key=k) then errors:=array_append(errors,'Unexpected field: '||k);
 elsif jsonb_typeof(p_payload->k)<>'string' or length(p_payload->>k)>8000 then errors:=array_append(errors,'Invalid field: '||k); end if;
 end loop;
 structured:=p_route not in ('individual','council');
 if structured and (p_complete or p_payload?'identity_schema') then
 if p_payload->>'identity_schema' is distinct from '2' then errors:=array_append(errors,'Structured personal details required');end if;
 foreach k in array array['first_name','surname','other_names','title','country_origin','country_residence','city','state_province'] loop
 if length(coalesce(p_payload->>k,''))>150 then errors:=array_append(errors,'Personal field too long: '||k);end if;
 end loop;
 if length(coalesce(p_payload->>'address',''))>500 then errors:=array_append(errors,'Address too long');end if;
 if coalesce(p_payload->>'name_order','') not in ('first','surname') then errors:=array_append(errors,'Select certificate name arrangement');end if;
 expected_name:=case when p_payload->>'name_order'='surname' then concat_ws(' ',nullif(btrim(p_payload->>'surname'),''),nullif(btrim(p_payload->>'first_name'),''),nullif(btrim(p_payload->>'other_names'),'')) else concat_ws(' ',nullif(btrim(p_payload->>'first_name'),''),nullif(btrim(p_payload->>'other_names'),''),nullif(btrim(p_payload->>'surname'),'')) end;
 if coalesce(btrim(p_payload->>'first_name'),'')<>'' and coalesce(btrim(p_payload->>'surname'),'')<>'' and p_payload->>'name' is distinct from expected_name then errors:=array_append(errors,'Certificate name does not match name components');end if;
 if coalesce(p_payload->>'phone','')<>'' and (p_payload->>'phone' !~ '^[+0-9() .-]{7,30}$' or length(regexp_replace(p_payload->>'phone','[^0-9]','','g')) not between 7 and 15 or p_payload->>'contact' is distinct from p_payload->>'phone') then errors:=array_append(errors,'Invalid telephone number');end if;
 if coalesce(p_payload->>'birth_date','')<>'' then
 begin
 if p_payload->>'birth_date' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'date';end if;
 birth:=(p_payload->>'birth_date')::date;
 if birth>current_date or birth<date '1900-01-01' then errors:=array_append(errors,'Invalid date of birth');end if;
 exception when others then errors:=array_append(errors,'Invalid date of birth');end;
 end if;
 select lower(email) into actor_email from auth.users where id=auth.uid();
 if actor_email is null or lower(p_payload->>'email') is distinct from actor_email then errors:=array_append(errors,'Registered account email required');end if;
 if coalesce(p_payload->>'funding_preference','') not in ('self','individual','organisation') then errors:=array_append(errors,'Select funding preference');end if;
 if p_complete then
 foreach k in array array['first_name','surname','phone'] loop if coalesce(btrim(p_payload->>k),'')='' then errors:=array_append(errors,'Missing: '||k);end if;end loop;
 if p_payload->>'name_confirmed' is distinct from 'yes' then errors:=array_append(errors,'Confirm certificate name');end if;
 end if;
 end if;
 if p_complete then
 for f in select field_key,label from nimena_v3_config.route_fields where rule_version='AGM-2026-12-12-v1' and route_code=p_route and required loop
 if coalesce(btrim(p_payload->>f.field_key),'')='' then errors:=array_append(errors,'Missing: '||f.label); end if;
 end loop;
 if coalesce(btrim(p_payload->>'name'),'')='' or coalesce(btrim(p_payload->>'contact'),'')='' then errors:=array_append(errors,'Name and contact required'); end if;
 if p_payload->>'declaration' is distinct from 'accepted' then errors:=array_append(errors,'Declaration required'); end if;
 if p_route='GM2' and coalesce(btrim(p_payload->>'training'),'')='' and coalesce(btrim(p_payload->>'service'),'')='' then errors:=array_append(errors,'Training and/or service evidence required'); end if;
 end if;
 return errors;
end $function$;
