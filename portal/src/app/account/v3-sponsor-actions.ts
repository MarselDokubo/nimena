"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {revisedRequest,revisedEnabled} from "@/lib/v3-isolated";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const root="/account?workspace=revised";
export async function v3SponsorAction(form:FormData){
 const account=await currentAccount();if(!account||!revisedEnabled())redirect("/");
 const read=(k:string)=>String(form.get(k)||"").trim();
 const op=read("op"),caseId=read("case_id"),revision=Number(read("revision"));
 if(!uuid.test(caseId)||!Number.isSafeInteger(revision)||revision<1)redirect(root+"&result=failed");
 const back=root+"&case="+caseId+(op==="sponsor_respond"?"&view=sponsors":"");
 const p:Record<string,unknown>={case_id:caseId,revision};
 if(op==="sponsor_select"&&account.roles.includes("v3_applicant")){p.slot=Number(read("slot"));p.person_id=read("person_id");if(![1,2].includes(p.slot as number)||!uuid.test(p.person_id as string))redirect(back+"&result=failed");}
 else if(op==="sponsor_clarify"&&account.roles.includes("v3_applicant")){p.id=read("id");p.message=read("message");if(!uuid.test(p.id as string))redirect(back+"&result=failed");}
 else if(op==="sponsor_respond"&&account.roles.includes("v3_sponsor")&&account.aal==="aal2"){
  p.id=read("id");p.outcome=read("outcome");if(!uuid.test(p.id as string)||!["endorsed","declined","withdrawn","clarification_required"].includes(p.outcome as string))redirect(back+"&result=failed");
  const att:Record<string,unknown>={};
  for(const k of ["relationship","acquaintance","capacity","professional_basis","character_competence","discrepancies","comments","clarification"])att[k]=read(k);
  for(const k of ["reviewed_version","supports","conflict_free","knows_work_character","fit_and_proper","information_accurate"])att[k]=form.get(k)==="on";
  p.attestation=att;
 }else redirect(back+"&result=failed");
 const r=await revisedRequest(op,p);
 redirect(back+"&result="+(r?.id?"sponsor_saved":"sponsor_blocked")+"#sponsorship");
}
