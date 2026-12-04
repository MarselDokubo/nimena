export const profileFields={surname:"Surname",other_names:"Other names",address:"Permanent address",birth_date:"Date of birth",sex:"Sex",origin:"Country of origin",residence:"Country of residence"};
export const backgroundSchemas={
 memberships:{column:"professional_memberships",title:"Professional memberships",singular:"Professional membership",fields:{body:"Professional body",grade:"Membership type or grade",number:"Membership number",effective_date:"Effective date"}},
 registrations:{column:"engineering_registrations",title:"Engineering council registrations",singular:"Registration",fields:{council:"Engineering council (COREN or other)",number:"Registration number"}},
 maritime:{column:"maritime_credentials",title:"Maritime credentials",singular:"Certificate of Competency",fields:{authority:"Issuing authority",level:"Certificate level",number:"Certificate number",stcw:"STCW regulation",issued_date:"Issue date",expiry_date:"Expiry date (if applicable)"}},
 sea:{column:"sea_service_records",title:"Sea-service records",singular:"Sea-service period",fields:{vessel:"Vessel name",vessel_type:"Vessel type",rank:"Rank",start_date:"Start date",end_date:"End date",engine_power:"Engine power (kW)",duties:"Engineering responsibilities"}}
} as const;
export type BackgroundKey=keyof typeof backgroundSchemas;
export type RecordFields=Record<string,string>;
export function maritimeRoute(route?:string|null){return route==="GM2"||route==="CM3";}
export function validDate(v:string, future=false){return /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(v)&&v>="1900-01-01"&&(future||v<=new Date().toISOString().slice(0,10))&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;}
export function validateBackground(section:BackgroundKey,raw:FormDataEntryValue|null){
 if(typeof raw!=="string"||raw.length>40000)return {error:"Records could not be read.",records:[]};
 let rows:unknown;try{rows=JSON.parse(raw)}catch{return {error:"Invalid records.",records:[]}}
 if(!Array.isArray(rows)||rows.length>30)return {error:"Enter no more than 30 records.",records:[]};
 const records:RecordFields[]=[];
 for(const [i,row] of rows.entries()){
 const record:RecordFields={};
 for(const key of Object.keys(backgroundSchemas[section].fields)){
 const v=row?.[key];if(typeof v!=="string"||v.length>(key==="duties"?1000:200))return {error:"Record "+(i+1)+": check "+key.replaceAll("_"," ")+".",records:[]};
 record[key]=v.trim();
 if(!record[key]&&key!=="expiry_date")return {error:"Record "+(i+1)+": complete "+key.replaceAll("_"," ")+".",records:[]};
 if(key.endsWith("_date")&&record[key]&&!validDate(record[key],key==="expiry_date"))return {error:"Record "+(i+1)+": enter a valid date.",records:[]};
 }
 if(section==="sea"&&(record.end_date<record.start_date||!Number.isFinite(Number(record.engine_power))||Number(record.engine_power)<=0))return {error:"Check sea-service dates and positive engine power.",records:[]};
 if(section==="maritime"&&record.expiry_date&&record.expiry_date<record.issued_date)return {error:"Expiry cannot precede issue date.",records:[]};
 records.push(record);
 }
 return {error:"",records};
}
