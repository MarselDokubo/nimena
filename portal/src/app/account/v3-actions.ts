"use server";
import {redirect} from "next/navigation";
import {revisedRequest,revisedEnabled} from "@/lib/v3-isolated";
import {deliverInvitation} from "@/lib/v3-mail";
import {currentAccount} from "@/lib/account-session";
import {certificateName} from "./v3-identity";
const root="/account?workspace=revised";
export async function revisedAction(form:FormData){
 const account=await currentAccount();
 if(!revisedEnabled()||!account)redirect("/");
 const op=String(form.get("op")||""),caseId=String(form.get("case_id")||""),revision=Number(form.get("revision")||0);
 const p:Record<string,unknown>={case_id:caseId,revision};
 if(op==="create"){p.grade=String(form.get("grade")||"");p.route=String(form.get("route")||"");}
 else if(op==="save"||op==="ready"){
  const data:Record<string,string>={};
  for(const [k,v] of form.entries())if(k.startsWith("field_")&&typeof v==="string")data[k.slice(6)]=v;
  if(data.identity_schema==="2"){data.email=account.email;for(const k of ["first_name","surname","other_names","phone"])data[k]=(data[k]||"").trim();if(data.first_name&&data.surname)data.name=certificateName(data);if(data.phone)data.contact=data.phone;}
  p.payload=data;
 }else if(op==="request_benefactor"){p.email=String(form.get("email")||"");p.purpose=String(form.get("purpose")||"");const amount=String(form.get("amount_ngn")||"");p.limit_kobo=/^\d{1,9}(\.\d{1,2})?$/.test(amount)?String(Math.round(Number(amount)*100)):"";p.consent=String(form.get("consent")||"");}
 else if(op==="respond"){p.id=String(form.get("id")||"");p.decision=String(form.get("decision")||"");}
 else if(op==="revoke_benefactor"){p.id=String(form.get("id")||"");}
 else if(op==="cm3"){try{p.report=JSON.parse(String(form.get("report")||""));}catch{redirect(root+"&case="+encodeURIComponent(caseId)+"&result=invalid");}p.conflict_free=String(form.get("conflict_free")||"");}
 else if(["evidence_add","evidence_review","professional_finding","portfolio_add"].includes(op)){
 for(const [k,v] of form.entries())if(k.startsWith("p_")&&typeof v==="string")p[k.slice(2)]=v;
 }
 else redirect(root+"&result=invalid");
 const r=await revisedRequest(op,p);
 if(op==="request_benefactor"&&typeof r?.id==="string")await deliverInvitation(r.id);
 const id=op==="create"&&typeof r?.id==="string"?r.id:caseId;
 const path=root+(id?"&case="+encodeURIComponent(id):"");
 const outcome=!r?"failed":Array.isArray(r.errors)&&r.errors.length?"incomplete":"saved";
 const support=["request_benefactor","revoke_benefactor"].includes(op);
 redirect(path+(support?"&view=funding":"")+"&result="+outcome);
}
