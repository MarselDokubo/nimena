"use server";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {deliverV2Mail} from "@/lib/v2-mail";
import {redirect} from "next/navigation";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function v2SponsorAction(form:FormData){
 if(process.env.NIMENA_V2_ENABLED!=="true"||!await currentAccount())redirect("/");
 const field=(k:string,n=2000)=>String(form.get(k)||"").trim().slice(0,n);
 const id=field("case_id",36),version=Number(form.get("version")),op=field("operation",30);
 if(!uuid.test(id)||!Number.isSafeInteger(version)||version<1)redirect("/account?workspace=v2&result=invalid");
 const back="/account?workspace=v2&"+(op==="sponsor_response"?"view=sponsors&":"section=review&")+"case="+id;
 let r:Response|null=null;
 if(op==="select_sponsor"){
 const person=field("person_id",36),slot=Number(form.get("slot"));if(!uuid.test(person)||![1,2].includes(slot))redirect(back+"&result=invalid");
 r=await workflowRequest("rpc/v2_select_sponsor",{p_case:id,p_version:version,p_slot:slot,p_person:person});
 }else if(op==="sponsor_response"){
 const request=field("request_id",36),outcome=field("outcome",40);
 if(!uuid.test(request)||!["endorsed","clarification_required","declined","withdrawn"].includes(outcome))redirect(back+"&result=invalid");
 const attestation:Record<string,unknown>={};
 for(const k of ["relationship","acquaintance","capacity","professional_basis","character_competence","discrepancies","comments","clarification"])attestation[k]=field(k);
 for(const k of ["supports","reviewed_version","conflict_free","knows_work_character","fit_and_proper","information_accurate"])attestation[k]=form.get(k)==="on";
 r=await workflowRequest("rpc/v2_sponsor_response",{p_case:id,p_version:version,p_request:request,p_outcome:outcome,p_attestation:attestation});
 }else if(op==="respond_to_sponsor"){
 const request=field("request_id",36);if(!uuid.test(request))redirect(back+"&result=invalid");
 r=await workflowRequest("rpc/v2_respond_to_sponsor",{p_case:id,p_version:version,p_request:request,p_message:field("message")});
 }
 if(r?.ok)await deliverV2Mail();
 redirect(back+"&result="+(r?.ok?"sponsor_saved":"sponsor_blocked")+"#sponsorship");
}
