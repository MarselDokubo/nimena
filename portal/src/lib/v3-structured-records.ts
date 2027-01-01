// Shared draft and print representation. Existing V2 editor data shapes are retained.
export const recordSchemas={"qualification_records":{"institution":200,"qualification":150,"discipline":150,"award_year":4,"status":20},"experience_records":{"employer":200,"position":150,"practice_type":60,"start_date":10,"end_date":10,"current":0,"responsibilities":1500,"projects":1000},"professional_memberships":{"body":200,"grade":200,"number":200,"effective_date":10},"engineering_registrations":{"council":200,"number":200},"maritime_credentials":{"authority":200,"level":200,"number":200,"stcw":200,"issued_date":10,"expiry_date":10},"sea_service_records":{"vessel":200,"vessel_type":200,"rank":200,"start_date":10,"end_date":10,"engine_power":200,"duties":1000},"publication_records":{"title":500,"authors":500,"outlet":500,"publication_date":10,"citation":1000,"evidence":1000},"agm_attendance_records":{"event":500,"attendance_date":10,"evidence":1000},"institutional_service_records":{"activity":500,"role":200,"start_date":10,"end_date":10,"contribution":1500,"evidence":1000}} as const;
export const recordTitles={"qualification_records":"Academic qualifications","experience_records":"Employment and professional experience","professional_memberships":"Professional memberships","engineering_registrations":"Engineering council registrations","maritime_credentials":"Maritime credentials","sea_service_records":"Sea-service records","publication_records":"Publication portfolio","agm_attendance_records":"NIMENA AGM attendance","institutional_service_records":"Institutional service and contributions"} as const;
export type RecordKey=keyof typeof recordSchemas;
export const recordKeys=Object.keys(recordSchemas) as RecordKey[];
export const fellowshipRecordKeys:RecordKey[]=["publication_records","agm_attendance_records","institutional_service_records"];
export const applicableRecords=(route:string):RecordKey[]=>route==="individual"||route==="council"?[]:recordKeys.filter(k=>(!["maritime_credentials","sea_service_records"].includes(k)||["GM2","CM3"].includes(route))&&(!fellowshipRecordKeys.includes(k)||route==="F1"));
export function parseRecordRows(raw:string|undefined):Record<string,unknown>[]{
 if(!raw)return [];
 try{const rows:unknown=JSON.parse(raw);return Array.isArray(rows)?rows.filter((r):r is Record<string,unknown>=>!!r&&typeof r==="object"&&!Array.isArray(r)):[];}catch{return [];}
}
export const recordLabels:Record<string,string>={institution:"Institution",qualification:"Qualification",discipline:"Course or discipline",award_year:"Year awarded",status:"Qualification status",employer:"Employer / organisation",position:"Position / rank",practice_type:"Type of practice",start_date:"Start date",end_date:"End date",current:"Current employment",responsibilities:"Key responsibilities",projects:"Projects or achievements",body:"Professional body",grade:"Membership grade",number:"Registration / membership / certificate number",effective_date:"Effective date",council:"Engineering council",authority:"Issuing authority",level:"Certificate level",stcw:"STCW regulation",issued_date:"Issue date",expiry_date:"Expiry date",vessel:"Vessel name",vessel_type:"Vessel type",rank:"Rank",engine_power:"Engine power (kW)",duties:"Engineering responsibilities","title":"Publication title","authors":"Authors","outlet":"Recognised publication outlet","publication_date":"Publication date","citation":"Full citation","evidence":"Verifiable evidence reference / official record","event":"NIMENA AGM event","attendance_date":"Attendance date","activity":"Institutional activity","role":"Role or appointment","contribution":"Contribution, mentoring and impact"};
const optional:Record<RecordKey,string[]>={"qualification_records":["award_year"],"experience_records":["end_date","projects"],"professional_memberships":[],"engineering_registrations":[],"maritime_credentials":["expiry_date"],"sea_service_records":[],"publication_records":[],"agm_attendance_records":[],"institutional_service_records":["end_date"]};
const practiceTypes=["Shore-based","Seagoing","Offshore","Shipyard / dry dock","Internship / cadetship","Other"];
const validDate=(v:string,allowFuture=false)=>/^\d{4}-\d{2}-\d{2}$/.test(v)&&v>="1900-01-01"&&(allowFuture||v<=new Date().toISOString().slice(0,10))&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
export function validateStructuredRecords(route:string,values:Record<string,string>,complete:boolean):string[]{
 const errors:string[]=[];
 for(const key of recordKeys){
  const raw=values[key];if(raw===undefined)continue;
  if(!applicableRecords(route).includes(key)){errors.push(recordTitles[key]+": not applicable to this pathway.");continue;}
  let rows:unknown;try{rows=JSON.parse(raw);}catch{rows=null;}
  if(raw.length>40000||!Array.isArray(rows)||rows.length>30){errors.push(recordTitles[key]+": invalid data or maximum 30 records exceeded.");continue;}
  const schema:Record<string,number>=recordSchemas[key],seen=new Set<string>();
  for(const [i,row] of rows.entries()){
   const prefix=recordTitles[key]+" "+(i+1)+": ",before=errors.length;
   if(!row||typeof row!=="object"||Array.isArray(row)||Object.keys(row).some(k=>!Object.hasOwn(schema,k)&&!(key==="qualification_records"&&k==="catalog_review_fields"))){errors.push(prefix+"invalid fields.");continue;}
   if(key==="qualification_records"&&row.catalog_review_fields!==undefined&&(!Array.isArray(row.catalog_review_fields)||row.catalog_review_fields.some((k:unknown)=>typeof k!=="string"||!["institution","qualification","discipline"].includes(k))))errors.push(prefix+"invalid catalogue review fields.");
   for(const [field,max] of Object.entries(schema)){
    const v=row[field];if(max===0){if(typeof v!=="boolean")errors.push(prefix+"invalid current-employment flag.");continue;}
    if(typeof v!=="string"||v.length>max){errors.push(prefix+"invalid "+(recordLabels[field]||field)+".");continue;}
    if(!v.trim()){if(complete&&!optional[key].includes(field))errors.push(prefix+"enter "+(recordLabels[field]||field)+".");continue;}
    if(field.endsWith("_date")&&!validDate(v,field==="expiry_date"))errors.push(prefix+"invalid "+recordLabels[field]+".");
   }
   if(errors.length!==before)continue;
   if(key==="publication_records"||key==="agm_attendance_records"){
    const parts=key==="publication_records"?[row.title,row.publication_date]:[row.event,row.attendance_date];
    if(parts.every(x=>typeof x==="string"&&x.trim())){const identity=parts.map(x=>x.trim().replace(/\s+/g," ").toLowerCase()).join("|");if(seen.has(identity))errors.push(prefix+"duplicate record.");seen.add(identity);}
   }
   if(key==="institutional_service_records"&&row.start_date&&row.end_date&&row.end_date<row.start_date)errors.push(prefix+"check service dates.");
   if(key==="qualification_records"){
    if(row.status&&!["awarded","in_progress"].includes(row.status))errors.push(prefix+"select a valid status.");
    if(row.status==="awarded"&&(complete||row.award_year)&&(!/^\d{4}$/.test(row.award_year)||Number(row.award_year)<1900||Number(row.award_year)>new Date().getFullYear()))errors.push(prefix+"enter a valid award year.");
    if(row.status==="in_progress"&&row.award_year)errors.push(prefix+"in-progress qualifications cannot have an award year.");
   }
   if(key==="experience_records"){
    if(row.practice_type&&!practiceTypes.includes(row.practice_type))errors.push(prefix+"select a valid practice type.");
    if((row.current&&row.end_date)||(!row.current&&complete&&!row.end_date)||(row.start_date&&row.end_date&&row.end_date<row.start_date))errors.push(prefix+"check employment dates.");
   }
   if(key==="sea_service_records"&&((row.start_date&&row.end_date&&row.end_date<row.start_date)||(row.engine_power&&(!/^\d+(\.\d+)?$/.test(row.engine_power)||Number(row.engine_power)<=0))))errors.push(prefix+"check service dates and positive engine power.");
   if(key==="maritime_credentials"&&row.issued_date&&row.expiry_date&&row.expiry_date<row.issued_date)errors.push(prefix+"expiry cannot precede issue date.");
  }
 }
 return errors;
}
