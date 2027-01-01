// CSV escaping, including formula injection prevention for spreadsheet applications.
export const exportFields:Record<string,string[]>={"applications":["id","name","grade","route_code","revision","state","stage","updated_at"],"appointments":["email","office","role","starts_at","ends_at","revoked_at","assignable","authority"],"directory":["person_id","display_name","membership_number","grade","available","financial_valid_until","fellowship_source","fellowship_verified_until","held"],"tariffs":["charge_code","basis","purpose","amount_minor","currency","amount_kind","charging_condition","approved_authority","actual_commencement_on","enabled"],"payments":["reference","case_id","case_revision","charge_code","amount_minor","currency","state","provider_id","paid_at"],"register":["case_id","membership_number","name","grade","effective_date","status"],"audit":["recorded_at","actor_id","action","object_id"],"changes":["recorded_at","actor_id","action","object_id","reason","authority"],"requests":["recorded_at","kind","target","request_text","authority","requested_by"]};
export function csvCell(value:unknown):string{
 let s=value===null||value===undefined?"":typeof value==="object"?JSON.stringify(value):String(value);
 if(typeof value==="string"&&/^[\s\u0000-\u001f]*[=+\-@]/u.test(s)||typeof value==="string"&&/^[\t\r\n]/.test(s))s="'"+s;
 return '"'+s.replaceAll('"','""')+'"';
}
export function reportCSV(section:string,rows:Record<string,unknown>[]):string{
 const cols=Object.hasOwn(exportFields,section)?exportFields[section]:undefined;if(!cols)throw new Error("Invalid report");
 return "\uFEFF"+[cols.map(csvCell).join(","),...rows.map(r=>cols.map(k=>csvCell(r[k])).join(","))].join("\r\n")+"\r\n";
}
