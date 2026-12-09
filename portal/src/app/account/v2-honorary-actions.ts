"use server";
import {redirect} from "next/navigation";
import {cookies} from "next/headers";
import {currentAccount,authConfig,sessionCookie} from "@/lib/account-session";
import {scanHonoraryEvidence} from "@/lib/v2-malware-scanner";
import {workflowRequest} from "@/lib/application-workflow";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function honoraryAction(form:FormData){
 const back="/account?workspace=v2&view=honorary&result=";
 if(process.env.NIMENA_V2_ENABLED!=="true"||!await currentAccount())redirect("/");
 const action=String(form.get("action")||""),id=String(form.get("id")||""),version=Number(form.get("version")||1),person=String(form.get("person")||""),pathway=String(form.get("pathway")||"");
 if(!["create","save","invite","submit","endorse"].includes(action)||(action!=="create"&&!uuid.test(id))||!Number.isSafeInteger(version)||version<1||(action==="invite"&&!uuid.test(person)))redirect(back+"invalid");
 const pkg:Record<string,string>={};
 for(const k of ["nominee_name","nominee_profile","nomination_letter","nimena_contribution","maritime_contribution","evidence_references","motion_text","motion_reference","motion_date"])pkg[k]=String(form.get(k)||"").trim();
 const attestation={relationship:String(form.get("relationship")||""),basis:String(form.get("basis")||""),reviewed_version:form.get("reviewed_version")==="on",conflict_free:form.get("conflict_free")==="on",not_nominee:form.get("not_nominee")==="on",supports:form.get("supports")==="on"};
 const r=await workflowRequest("rpc/v2_honorary_action",{p_action:action,p_id:id||null,p_version:version,p_pathway:pathway||null,p_package:pkg,p_person:person||null,p_attestation:attestation});
 redirect(back+(r?.ok?"honorary_saved":"honorary_blocked"));
}

export async function honoraryScreenAction(form:FormData){
 const back="/account?workspace=v2&view=honorary&result=";
 if(process.env.NIMENA_V2_ENABLED!=="true"||!await currentAccount())redirect("/");
 const id=String(form.get("id")||""),version=Number(form.get("version")),review:Record<string,unknown>={};
 if(!uuid.test(id)||!Number.isSafeInteger(version)||version<1)redirect(back+"invalid");
 for(const k of ["conflict_free","nonmember_checked","package_checked","test_only_confirmed","motion_checked"])review[k]=form.get(k)==="on";
 for(const k of ["register_reference","identity_reference","contribution_reference","note","motion_verification_reference"])review[k]=String(form.get(k)||"").trim().slice(0,2000);
 const r=await workflowRequest("rpc/v2_honorary_screen",{p_id:id,p_version:version,p_review:review});
 redirect(back+(r?.ok?"honorary_screened":"honorary_blocked"));
}
export async function honoraryRouteAction(form:FormData){
 const id=String(form.get("id")||""),version=Number(form.get("version")),back="/account?workspace=v2&view=office-secretariat&case="+encodeURIComponent(id)+"&result=";
 if(process.env.NIMENA_V2_ENABLED!=="true"||!await currentAccount())redirect("/");
 if(!uuid.test(id)||!Number.isSafeInteger(version)||version<1)redirect("/account?workspace=v2&result=invalid");
 const r=await workflowRequest("rpc/v2_honorary_route",{p_case:id,p_version:version,p_note:String(form.get("note")||"").trim().slice(0,2000),p_conflict_free:form.get("conflict_free")==="on"});
 redirect(back+(r?.ok?"forwarded":"honorary_document_hold"));
}

export async function honoraryUpload(form:FormData){
 const back="/account?workspace=v2&view=honorary&result=";
 const account=await currentAccount(),config=authConfig(),token=(await cookies()).get(sessionCookie)?.value;
 const id=String(form.get("id")||""),category=String(form.get("category")||""),file=form.get("file");
 const types:Record<string,string>={"application/pdf":"pdf","image/jpeg":"jpg","image/png":"png"};
 if(process.env.NIMENA_V2_ENABLED!=="true"||!account||account.aal!=="aal2"||!config||!token||!uuid.test(id)||!["nomination_letter","nominee_profile","contribution_evidence","council_motion"].includes(category)||!(file instanceof File)||!file.size||file.size>3145728||!Object.hasOwn(types,file.type))redirect(back+"invalid");
 const bytes=new Uint8Array(await file.arrayBuffer()),signature=file.type==="application/pdf"?[37,80,68,70,45]:file.type==="image/jpeg"?[255,216,255]:[137,80,78,71,13,10,26,10];
 if(!signature.every((v,i)=>bytes[i]===v))redirect(back+"invalid");
 const stem=file.name.replace(/\.[^.]*$/,"").replace(/[^A-Za-z0-9_-]/g,"_").slice(0,90)||"document",name=crypto.randomUUID()+"_"+stem+"."+types[file.type];
 let ok=false;
 try{const res=await fetch(config.url+"/storage/v1/object/nimena-v2-evidence/"+account.id+"/"+id+"/"+category+"/"+name,{method:"POST",headers:{apikey:config.key,Authorization:"Bearer "+token,"Content-Type":file.type,"x-upsert":"false"},body:bytes,cache:"no-store",signal:AbortSignal.timeout(20000)});ok=res.ok;}catch{}
 redirect(back+(ok?"honorary_saved":"honorary_blocked"));
}

export async function honoraryDocumentAction(form:FormData){
 const id=String(form.get("id")||""),version=Number(form.get("version")),evidence=String(form.get("evidence")||""),op=String(form.get("operation")||"");
 const back="/account?workspace=v2&view=office-secretariat&case="+encodeURIComponent(id)+"&result=";
 if(process.env.NIMENA_V2_ENABLED!=="true"||!await currentAccount())redirect("/");
 if(!uuid.test(id)||!uuid.test(evidence)||!Number.isSafeInteger(version)||version<1)redirect("/account?workspace=v2&result=invalid");
 if(op==="scan"){const result=await scanHonoraryEvidence(id,version,evidence);redirect(back+"honorary_scan_"+result);}
 if(op==="verify"){
 const r=await workflowRequest("rpc/v2_honorary_verify_evidence",{p_case:id,p_version:version,p_evidence:evidence,p_reference:String(form.get("reference")||"").trim().slice(0,500),p_note:String(form.get("note")||"").trim().slice(0,2000),p_conflict_free:form.get("conflict_free")==="on"});
 redirect(back+(r?.ok?"honorary_document_verified":"honorary_document_hold"));
 }
 redirect(back+"invalid");
}
