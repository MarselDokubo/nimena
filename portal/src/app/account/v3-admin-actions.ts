"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
const root="/account?workspace=revised&view=admin";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function v3AdminAction(form:FormData){
 const a=await currentAccount();if(!revisedEnabled()||a?.aal!=="aal2"||!a.roles.includes("v3_admin"))redirect("/");
 const val=(k:string)=>String(form.get(k)||"").trim(),op=val("op");
 const p:Record<string,unknown>={reason:val("reason"),authority:val("authority")};
 let back=root;
 if(op==="admin_assignment"){
 const cid=val("case_id"),user=val("user_id"),rev=Number(val("revision")),office=val("office"),enabled=val("enabled");
 if(!uuid.test(cid)||!uuid.test(user)||!Number.isSafeInteger(rev)||rev<1||!["secretariat","committee","board","committee_chair","board_chair","national_chair","council","council_chair","finance"].includes(office)||!["true","false"].includes(enabled))redirect(root+"&result=blocked");
 Object.assign(p,{case_id:cid,user_id:user,revision:rev,office,enabled:enabled==="true"});back+="&section=applications&case="+cid;
 }else if(op==="admin_directory_hold"){
 const id=val("person_id"),enabled=val("enabled");if(!uuid.test(id)||!["true","false"].includes(enabled))redirect(root+"&result=blocked");
 Object.assign(p,{person_id:id,enabled:enabled==="true"});back+="&section=directory";
 }else if(op==="admin_configuration_request"){
 const kind=val("kind");if(!["appointment","tariff","directory_verification","register_correction","criterion_matrix"].includes(kind))redirect(root+"&result=blocked");
 Object.assign(p,{kind,target:val("target"),request_text:val("request_text")});back+="&section=requests";
 }else redirect(root+"&result=blocked");
 const r=await revisedRequest(op,p);redirect(back+"&result="+(r?.id?"admin_saved":"blocked"));
}
