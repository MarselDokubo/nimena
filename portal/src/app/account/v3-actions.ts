"use server";
import {redirect} from "next/navigation";
import {revisedRequest,revisedEnabled} from "@/lib/v3-isolated";
import {deliverInvitation} from "@/lib/v3-mail";
import {currentAccount,sessionCookie} from "@/lib/account-session";
import {cookies} from "next/headers";
import {certificateName} from "./v3-identity";
import {canonicalAcademicValue,academicFields} from "@/lib/academic-catalog";
import {validateStructuredRecords} from "@/lib/v3-structured-records";

const root="/account?workspace=revised";
async function normalizedIntake(form:FormData,email:string){
 const data:Record<string,string>={};
 for(const [k,v] of form.entries())if(k.startsWith("field_")&&typeof v==="string")data[k.slice(6)]=v;
 if(data.identity_schema==="2"){data.email=email;for(const k of ["first_name","surname","other_names","phone"])data[k]=(data[k]||"").trim();if(data.first_name&&data.surname)data.name=certificateName(data);if(data.phone)data.contact=data.phone;}
 // Canonicalize known aliases on the server, leaving unlisted entries for review.
 const route=String(form.get("route")||"");
 if(route==="ST1"&&data.programme)data.programme=canonicalAcademicValue("discipline",data.programme)||data.programme.trim();
 if(["ST1","ST2","GM1"].includes(route)&&data.institution)data.institution=canonicalAcademicValue("institution",data.institution)||data.institution.trim();
 if(route==="ST1"&&data.level)data.level=canonicalAcademicValue("qualification",data.level)||data.level.trim();
 if(data.discipline)data.discipline=canonicalAcademicValue("discipline",data.discipline)||data.discipline.trim();
 if(["GM1","GM3","CM2","CM4"].includes(route)&&data.award)data.award=canonicalAcademicValue("qualification",data.award)||data.award.trim();
 // Recompute catalogue review hints from actual structured qualification values on the server.
 if(data.qualification_records){try{const rows:unknown=JSON.parse(data.qualification_records);if(Array.isArray(rows)&&rows.every(q=>q&&typeof q==="object"&&!Array.isArray(q)&&academicFields.every(k=>typeof q[k]==="string"))){data.qualification_records=JSON.stringify(rows.map(q=>({...q,...Object.fromEntries(academicFields.map(k=>[k,canonicalAcademicValue(k,q[k])||q[k].trim()])),catalog_review_fields:academicFields.filter(k=>!canonicalAcademicValue(k,q[k]))})));}}catch{/* Invalid input remains unchanged so validation rejects it. */}}
 if(data.funding_preference==="self")for(const k of Object.keys(data))if(k.startsWith("benefactor_"))delete data[k];
 return data;
}
export async function saveV3Draft(form:FormData):Promise<{ok:boolean;revision?:number;errors?:string[]}>{
 const account=await currentAccount();
 if(!revisedEnabled()||!account)return {ok:false};
 const caseId=String(form.get("case_id")||""),revision=Number(form.get("revision")||0);
 const detail=await revisedRequest("detail",{case_id:caseId});
 if(!detail?.case||detail.case.state!=="draft"||detail.case.revision!==revision||detail.assigned)return {ok:false,errors:["Draft changed or is no longer editable. Reload before retrying."]};
 form.set("route",detail.case.route_code);
 const payload=await normalizedIntake(form,account.email);
 const errors=validateStructuredRecords(detail.case.route_code,payload,false);
 if(errors.length)return {ok:false,errors};
 const r=await revisedRequest("save",{case_id:caseId,revision,payload});
 if(!r||!Number.isInteger(r.case?.revision))return {ok:false,errors:Array.isArray(r?.errors)?r.errors:undefined};
 return {ok:true,revision:r.case.revision};
}
export async function revisedAction(form:FormData){
 const account=await currentAccount();
 if(!revisedEnabled()||!account)redirect("/");
 const op=String(form.get("op")||""),caseId=String(form.get("case_id")||""),revision=Number(form.get("revision")||0);
 const sendShared=async(requestId:string)=>{
  const token=(await cookies()).get(sessionCookie)?.value;
  if(!token||!account.roles.some(r=>r==="v3_applicant"||r==="v3_nominator"))return "mail_failed";
  try{
   const response=await fetch("https://nimena-membership-portal.vercel.app/api/v3/benefactor-mail",{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify({case_id:caseId,request_id:requestId}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(30000)});
   const outcome=await response.json();
   return response.ok&&outcome.state==="provider_accepted"?"mail_sent":outcome.state==="not_queued"?"mail_not_queued":"mail_failed";
  }catch{return "mail_failed";}
 };
 if(op==="send_benefactor_mail"){
  const requestId=String(form.get("id")||"");
  const outcome=process.env.NIMENA_V3_SHARED_DB==="true"?await sendShared(requestId):"mail_failed";
  redirect(root+"&case="+encodeURIComponent(caseId)+"&view=funding&result="+outcome);
 }
 const p:Record<string,unknown>={case_id:caseId,revision};
 if(op==="create"){p.grade=String(form.get("grade")||"");p.route=String(form.get("route")||"");}
 else if(op==="save"||op==="ready"){
  const detail=await revisedRequest("detail",{case_id:caseId});
  if(!detail?.case||detail.assigned)redirect(root+"&result=invalid");
  form.set("route",detail.case.route_code);
  const data=await normalizedIntake(form,account.email);
  if(validateStructuredRecords(detail.case.route_code,data,op==="ready").length)redirect(root+"&case="+encodeURIComponent(caseId)+"&result=incomplete");
  p.payload=data;
 }else if(op==="request_benefactor"){p.email=String(form.get("email")||"");p.purpose=String(form.get("purpose")||"");const amount=String(form.get("amount_ngn")||"");p.limit_kobo=/^\d{1,9}(\.\d{1,2})?$/.test(amount)?String(Math.round(Number(amount)*100)):"";p.consent=String(form.get("consent")||"");}
 else if(op==="respond"){p.id=String(form.get("id")||"");p.decision=String(form.get("decision")||"");}
 else if(op==="revoke_benefactor"){p.id=String(form.get("id")||"");}
 else if(op==="request_correction"){p.reason=String(form.get("p_reason")||"");p.conflict_free=String(form.get("p_conflict_free")||"");}
 else if(op==="open_correction"){}
 else if(op==="cm3"){try{p.report=JSON.parse(String(form.get("report")||""));}catch{redirect(root+"&case="+encodeURIComponent(caseId)+"&result=invalid");}p.conflict_free=String(form.get("conflict_free")||"");}
 else if(["evidence_add","evidence_review","professional_finding","portfolio_add"].includes(op)){
 for(const [k,v] of form.entries())if(k.startsWith("p_")&&typeof v==="string")p[k.slice(2)]=v;
 }
 else redirect(root+"&result=invalid");
 const r=await revisedRequest(op,p);
 let mailOutcome:string|undefined;
 if(op==="request_benefactor"&&typeof r?.id==="string"){if(process.env.NIMENA_V3_SHARED_DB==="true")mailOutcome=await sendShared(r.id);else await deliverInvitation(r.id);}
 const id=op==="create"&&typeof r?.id==="string"?r.id:caseId;
 const path=root+(id?"&case="+encodeURIComponent(id):"");
 const outcome=!r?"failed":Array.isArray(r.errors)&&r.errors.length?"incomplete":mailOutcome||"saved";
 const support=["request_benefactor","revoke_benefactor"].includes(op);
 redirect(path+(support?"&view=funding":"")+"&result="+outcome);
}
