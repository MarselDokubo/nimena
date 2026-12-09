"use server";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {redirect} from "next/navigation";
import {deliverV2Mail} from "@/lib/v2-mail";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const allowed=new Set(["student","graduate","associate","corporate","fellow"]);
function field(form:FormData,key:string,max=2000){return String(form.get(key)||"").trim().slice(0,max);}
export async function v2Action(form:FormData){
 if(process.env.NIMENA_V2_ENABLED!=="true"||!(await currentAccount())) redirect("/");
 const op=field(form,"operation",30),id=field(form,"case_id",36),version=Number(form.get("version"));
 const snapshot={full_name:field(form,"full_name",200),telephone:field(form,"telephone",80),qualifications:field(form,"qualifications",8000),experience:field(form,"experience",8000),contributions:field(form,"contributions",8000)};
 let name:string,body:Record<string,unknown>;
 if(op==="read_notification"){
 const nid=field(form,"notification_id",36);if(!uuid.test(nid))redirect("/account?workspace=v2&result=invalid");name="v2_read_notification";body={p_id:nid};
 }else if(op==="create"){
 const grade=field(form,"grade",30),route=field(form,"route",80);
 if(!allowed.has(grade)||!route)redirect("/account?workspace=v2&result=invalid");
 name="v2_create_draft";body={p_grade:grade,p_route:route,p_snapshot:{...snapshot,completed_sections:["grade"]}};
 }else{
 if(!uuid.test(id)||!Number.isInteger(version)||version<1)redirect("/account?workspace=v2&result=invalid");
 if(op==="save"){name="v2_save_draft";body={p_case:id,p_version:version,p_snapshot:snapshot};}
 else if(op==="submit"){if(form.get("declaration")!=="on")redirect("/account?workspace=v2&result=invalid");name="v2_submit_draft";body={p_case:id,p_version:version,p_declaration:"I affirm that the information provided is complete and accurate."};}
 else if(op==="decision"){name="v2_decision";body={p_case:id,p_version:version,p_office:field(form,"office",40),p_action:field(form,"decision",40),p_note:field(form,"note"),p_conflict_free:form.get("conflict_free")==="on"};}
 else redirect("/account?workspace=v2&result=invalid");
 }
 const response=await workflowRequest("rpc/"+name,body);
 if(response?.ok&&(op==="submit"||op==="decision")) await deliverV2Mail();
 redirect("/account?workspace=v2&result="+(response?.ok?"saved":"blocked"));
}
