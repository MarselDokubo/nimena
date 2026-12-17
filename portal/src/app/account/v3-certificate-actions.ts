"use server";
import {redirect} from "next/navigation";
import {currentAccount,sessionCookie} from "@/lib/account-session";
import {cookies} from "next/headers";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function v3CertificateAction(form:FormData){
 const a=await currentAccount();if(!revisedEnabled()||a?.aal!=="aal2"||!a.roles.some(r=>r==="v3_officer"||r==="v3_reviewer"))redirect("/");
 const val=(k:string)=>String(form.get(k)||"").trim(),id=val("case_id"),office=val("office"),op=val("op"),revision=Number(val("revision")),reason=val("reason");
 if(!uuid.test(id)||!["secretariat","national_chair"].includes(office)||!["certificate_prepare","certificate_return","certificate_render_test","certificate_endorse_test"].includes(op)||!Number.isSafeInteger(revision)||revision<1||reason.length<3||reason.length>2000||form.get("conflict_free")!=="on")redirect("/account?workspace=revised&view=certificates&result=blocked");
 const p:Record<string,unknown>={case_id:id,office,revision,reason,conflict_free:"yes"};
 if(op==="certificate_prepare"){p.template_id=val("template_id");if(!uuid.test(p.template_id as string))redirect("/account?workspace=revised&view=certificates&result=blocked");}
 else{p.draft_id=val("draft_id");p.version=Number(val("version"));if(!uuid.test(p.draft_id as string)||!Number.isSafeInteger(p.version)||Number(p.version)<1)redirect("/account?workspace=revised&view=certificates&result=blocked");}
 if(op==="certificate_render_test"||op==="certificate_endorse_test"){
 const token=(await cookies()).get(sessionCookie)?.value;let saved=false;
 if(token&&process.env.NIMENA_V3_SHARED_DB==="true"){
 try{const r=await fetch("https://nimena-membership-portal.vercel.app/api/v3/certificate-test-service",{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify({...p,operation:op==="certificate_render_test"?"render":"endorse",digest:val("digest"),reviewed_exact:form.get("reviewed_exact")==="on"?"yes":"no"}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(30000)});saved=r.ok&&(await r.json()).state==="saved";}catch{}
 }
 redirect("/account?workspace=revised&view=certificates&office="+office+"&case="+id+"&result="+(saved?"certificate_saved":"blocked"));
 }
 const r=await revisedRequest(op,p);
 redirect("/account?workspace=revised&view=certificates&office="+office+"&case="+id+"&result="+(r?.id?"certificate_saved":"blocked"));
}
