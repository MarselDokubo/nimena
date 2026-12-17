"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function honoraryAction(form:FormData){
 const a=await currentAccount(),val=(k:string)=>String(form.get(k)||"").trim(),op=val("op"),id=val("case_id"),revision=Number(val("revision"));
 if(!revisedEnabled()||a?.aal!=="aal2"||!a.roles.some(r=>r==="v3_nominator"||r==="v3_sponsor")||!uuid.test(id)||!Number.isSafeInteger(revision)||revision<1)redirect("/");
 const p:Record<string,unknown>={case_id:id,revision};let back="/account?workspace=revised&case="+id;
 if(op==="honorary_select"){
 if(!a.roles.includes("v3_nominator")||!uuid.test(val("person_id"))||![1,2].includes(Number(val("slot"))))redirect("/");
 p.person_id=val("person_id");p.slot=Number(val("slot"));
 }else if(op==="honorary_respond"){
 if(!uuid.test(val("id"))||!["endorsed","declined","withdrawn"].includes(val("outcome")))redirect("/");
 p.id=val("id");p.outcome=val("outcome");const att:Record<string,unknown>={};for(const k of ["relationship","professional_basis","reason"])att[k]=val(k);for(const k of ["reviewed_version","supports","conflict_free","knows_work_character","fit_and_proper","information_accurate","not_nominee"])att[k]=form.get(k)==="on";p.attestation=att;back+="&view=honorary-endorsements";
 }else redirect("/");
 const r=await revisedRequest(op,p);redirect(back+"&result="+(r?.id?"saved":"blocked"));
}
