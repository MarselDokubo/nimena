"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function v3CertificateAction(form:FormData){
 const a=await currentAccount();if(!revisedEnabled()||a?.aal!=="aal2"||!a.roles.some(r=>r==="v3_officer"||r==="v3_reviewer"))redirect("/");
 const val=(k:string)=>String(form.get(k)||"").trim(),id=val("case_id"),office=val("office"),op=val("op"),revision=Number(val("revision")),reason=val("reason");
 if(!uuid.test(id)||!["secretariat","national_chair"].includes(office)||!["certificate_prepare","certificate_return"].includes(op)||!Number.isSafeInteger(revision)||revision<1||reason.length<3||reason.length>2000||form.get("conflict_free")!=="on")redirect("/account?workspace=revised&view=certificates&result=blocked");
 const p:Record<string,unknown>={case_id:id,office,revision,reason,conflict_free:"yes"};
 if(op==="certificate_prepare"){p.template_id=val("template_id");if(!uuid.test(p.template_id as string))redirect("/account?workspace=revised&view=certificates&result=blocked");}
 else{p.draft_id=val("draft_id");p.version=Number(val("version"));if(!uuid.test(p.draft_id as string)||!Number.isSafeInteger(p.version)||Number(p.version)<1)redirect("/account?workspace=revised&view=certificates&result=blocked");}
 const r=await revisedRequest(op,p);
 redirect("/account?workspace=revised&view=certificates&office="+office+"&case="+id+"&result="+(r?.id?"certificate_saved":"blocked"));
}
