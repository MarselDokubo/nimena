"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function certificateAction(form:FormData){
 const op=String(form.get("operation")||""),office=op==="wording"?"committee":"secretariat",back="/account?workspace=v2&view=certificates-"+office+"&result=";
 if(process.env.NIMENA_V2_ENABLED!=="true"||!await currentAccount())redirect("/");
 let r:Response|null=null;
 if(op==="wording"){
 const grade=String(form.get("grade")||""),version=Number(form.get("version")),wording=String(form.get("wording")||"").trim();
 if(!["student","graduate","associate","corporate","fellow","honorary"].includes(grade)||!Number.isSafeInteger(version)||version<1||wording.length<20||wording.length>12000)redirect(back+"invalid");
 r=await workflowRequest("rpc/v2_certificate_wording_test",{p_grade:grade,p_version:version,p_wording:wording});
 }else if(op==="prepare"){
 const id=String(form.get("case_id")||""),template=String(form.get("template_id")||"");
 if(!uuid.test(id)||!uuid.test(template))redirect(back+"invalid");
 r=await workflowRequest("rpc/v2_certificate_prepare_test",{p_case:id,p_template:template});
 }
 redirect(back+(r?.ok?"certificate_saved":"certificate_blocked"));
}
