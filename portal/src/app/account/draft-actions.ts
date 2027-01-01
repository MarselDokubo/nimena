"use server";
import { backgroundSchemas,validateBackground,validDate } from "@/lib/application-background";
import type { BackgroundKey } from "@/lib/application-background";
import { uploadPassport } from "./evidence-actions";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { policyCatalog,policyCode } from "@/lib/membership-policy";
import { authConfig,currentAccount,sessionCookie } from "@/lib/account-session";

async function persistDraft(form: FormData, keepInput: boolean):Promise<{error:string}> {
  const account = await currentAccount();
  if (!account || !account.roles.includes("applicant")) redirect("/");
  const config = authConfig();
  const token = (await cookies()).get(sessionCookie)?.value;
  if (!config || !token) redirect("/");
  const section = form.get("section");
  const fields: Record<string,Record<string,number>> = {grade:{grade_code:40,route_code:40},personal:{telephone:40},qualifications:{},experience:{},memberships:{},registrations:{},maritime:{},sea:{}};
  if(typeof section!=="string" || !Object.hasOwn(fields,section)) redirect("/account?draft=invalid");
  const limits=fields[section];
  const back="/account?workspace=applicant&section="+section;
  const invalid=(message:string):{error:string}=>{if(keepInput)return {error:message};redirect(back+"&draft=invalid");};
  const data: Record<string,unknown> = {};
  for (const [field,max] of Object.entries(limits)) {
    const value = form.get(field);
    if (typeof value !== "string" || value.length > max) return invalid("Check "+field+".");
    data[field] = value.trim();
  }
  if(section==="personal"){
    const profile:Record<string,string>={};
    for(const [key,max] of Object.entries({surname:75,other_names:74,address:1000,birth_date:10,sex:40,origin:100,residence:100})){
      const v=form.get(key);
      if(typeof v!=="string"||!v.trim()||v.length>max)return invalid("Complete "+key.replaceAll("_"," ")+".");
      profile[key]=v.trim();
    }
    if(!validDate(profile.birth_date))return invalid("Enter a valid date of birth.");
    if(!["Male","Female","Prefer not to say"].includes(profile.sex))return invalid("Select a valid sex option.");
    if(!data.telephone)return invalid("Enter a telephone number.");
    const photo=form.get("photo");
    if(photo instanceof File&&photo.size>0){const result=await uploadPassport({error:""},form);if(result.error)return invalid(result.error);}
    data.personal_profile=profile;data.full_name=profile.other_names+" "+profile.surname;
  }
  if(Object.hasOwn(backgroundSchemas,section)){
    const key=section as BackgroundKey;
    const result=validateBackground(key,form.get("background_records"));
    if(result.error)return invalid(result.error);
    data[backgroundSchemas[key].column]=result.records;
  }
  if(section==="qualifications"){
    const raw=form.get("qualification_records");
    let records:unknown;
    if(typeof raw!=="string"||raw.length>40000)return invalid("Qualification records could not be read. Please try again.");
    try{records=JSON.parse(raw)}catch{return invalid("Qualification records could not be read. Please try again.")}
    if(!Array.isArray(records)||records.length>30)return invalid("Enter no more than 30 qualifications.");
    const clean=[];
    for(const [index,record] of records.entries()){
      const label="Qualification "+(index+1)+": ";
      if(!record||typeof record!=="object"||Array.isArray(record))return invalid(label+"Invalid record.");
      const q:Record<string,string>={};
      for(const [key,max] of Object.entries({institution:200,qualification:150,discipline:150,status:20,award_year:4})){
        const value=record[key];if(typeof value!=="string"||value.length>max)return invalid(label+"Check "+key.replaceAll("_"," ")+" (maximum "+max+" characters).");q[key]=value.trim();
      }
      if(!q.institution||!q.qualification||!q.discipline||!["awarded","in_progress"].includes(q.status))return invalid(label+"Enter the institution, qualification, discipline and status.");
      if(q.status==="awarded"&&(!/^[0-9]{4}$/.test(q.award_year)||Number(q.award_year)<1900||Number(q.award_year)>new Date().getFullYear()))return invalid(label+"Enter a valid four-digit award year between 1900 and the current year.");
      if(q.status==="in_progress")q.award_year="";
      clean.push(q);
    }
    data.qualification_records=clean;
  }
  if(section==="experience"){
    const raw=form.get("experience_records");
    let records:unknown;
    if(typeof raw!=="string"||raw.length>150000)return invalid("Experience records could not be read.");
    try{records=JSON.parse(raw)}catch{return invalid("Experience records could not be read.")}
    if(!Array.isArray(records)||records.length>30)return invalid("Enter no more than 30 experience records.");
    const clean=[];
    const today=new Date().toISOString().slice(0,10);
    const validDate=(v:string)=>/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(v)&&v>="1900-01-01"&&v<=today&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
    for(const [index,record] of records.entries()){
      const label="Experience "+(index+1)+": ";
      if(!record||typeof record!=="object"||Array.isArray(record)||typeof record.current!=="boolean")return invalid(label+"Invalid record.");
      const q:Record<string,string>={};
      for(const [key,max] of Object.entries({employer:200,position:150,practice_type:40,start_date:10,end_date:10,responsibilities:1500,projects:1000})){
        const value=record[key];if(typeof value!=="string"||value.length>max)return invalid(label+"Check "+key.replaceAll("_"," ")+".");q[key]=value.trim();
      }
      if(!q.employer||!q.position||!q.responsibilities||!["Shore-based","Seagoing","Offshore","Shipyard / dry dock","Internship / cadetship","Other"].includes(q.practice_type))return invalid(label+"Complete all required fields.");
      if(!validDate(q.start_date))return invalid(label+"Enter a valid start date.");
      if(record.current)q.end_date="";
      else if(!validDate(q.end_date)||q.end_date<q.start_date)return invalid(label+"Enter an end date on or after the start date.");
      clean.push({...q,current:record.current});
    }
    data.experience_records=clean;
  }
  if(section==="grade"){
    const catalog=await policyCatalog();
    if(!catalog||!catalog.grades.some(g=>g.code===data.grade_code&&g.admission_mode==="application")||!catalog.routes.some(r=>r.grade_code===data.grade_code&&r.code===data.route_code)) redirect(back+"&draft=invalid");
    data.policy_code=policyCode;
  }
  let saved = false;
  let savedRoute:string|undefined;
  try {
    const headers = {apikey:config.key,Authorization:"Bearer "+token,"Content-Type":"application/json",Prefer:"return=representation"};
    const endpoint = config.url+"/rest/v1/application_drafts";
    const filter = "?user_id=eq."+encodeURIComponent(account.id);
    const existing = await fetch(endpoint+filter+"&select=user_id,route_code,completed_background_sections",{headers,cache:"no-store",signal:AbortSignal.timeout(8000)});
    if (existing.ok) {
      const rows = await existing.json();
      if (Array.isArray(rows)) {
        savedRoute=rows[0]?.route_code;
        if(Object.hasOwn(backgroundSchemas,section)){
          const row=rows[0];if(!row)return invalid("Save your membership grade first.");
          if(["maritime","sea"].includes(section)&&!["GM2","CM3"].includes(row.route_code))return invalid("This section is not applicable to your selected route.");
          data.completed_background_sections=[...new Set([...(Array.isArray(row.completed_background_sections)?row.completed_background_sections:[]),section])];
        }
        const response = await fetch(endpoint+(rows.length?filter:""),{method:rows.length?"PATCH":"POST",headers,body:JSON.stringify(rows.length?data:{...data,user_id:account.id}),cache:"no-store",signal:AbortSignal.timeout(8000)});
        if(response.ok) { const result=await response.json(); saved=Array.isArray(result)&&result.length===1; }
      }
    }
  } catch { /* Keep upstream errors out of the UI. */ }
  const next:Record<string,string>={grade:"personal",personal:"qualifications",qualifications:"experience",experience:"memberships",memberships:"registrations",registrations:["GM2","CM3"].includes(savedRoute||"")?"maritime":"documents",maritime:"sea",sea:"documents"};
  if(!saved&&keepInput)return {error:"Your records could not be saved. Your entries are still here; please try again."};
  redirect(saved?"/account?workspace=applicant&section="+next[section]+"&draft=saved":back+"&draft=failed");
}

export async function saveDraft(form:FormData):Promise<void>{await persistDraft(form,false);}
export async function saveQualifications(_previous:{error:string},form:FormData):Promise<{error:string}>{
  if(form.get("section")!=="qualifications")return {error:"Invalid application section."};
  return persistDraft(form,true);
}

export async function saveExperience(_previous:{error:string},form:FormData):Promise<{error:string}>{
 if(form.get("section")!=="experience")return {error:"Invalid application section."};
 return persistDraft(form,true);
}

export async function saveBackground(_previous:{error:string},form:FormData):Promise<{error:string}>{return persistDraft(form,true);}
