"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const field=(f:FormData,k:string,max:number)=>String(f.get(k)||"").trim().slice(0,max);
export async function recognitionAction(form:FormData){
 const account=await currentAccount();
 if(process.env.NIMENA_V2_ENABLED!=="true"||!account||account.aal!=="aal2")redirect("/account");
 const id=field(form,"case_id",36),version=Number(form.get("version")),op=field(form,"operation",30);
 if(!uuid.test(id)||!Number.isSafeInteger(version)||version<1)redirect("/account?workspace=v2&result=invalid");
 const back=op==="accept"?"/account?workspace=v2&view=nominee":"/account?workspace=v2&view=office-secretariat&case="+id;
 let r:Response|null=null;
 if(op==="recognition")r=await workflowRequest("rpc/v2_record_test_recognition",{p_case:id,p_version:version,p_status:field(form,"status",20),p_date:field(form,"event_date",10),p_reference:field(form,"event_reference",500),p_note:field(form,"note",2000),p_conflict_free:form.get("conflict_free")==="on"});
 if(op==="request")r=await workflowRequest("rpc/v2_request_honorary_account",{p_case:id,p_version:version,p_email:field(form,"email",254),p_reference:field(form,"identity_reference",500),p_conflict_free:form.get("conflict_free")==="on"});
 if(op==="accept")r=await workflowRequest("rpc/v2_accept_honorary_account",{p_case:id,p_version:version,p_consent:form.get("consent")==="on"});
 redirect(back+"&result="+(r?.ok?"recognition_saved":"recognition_blocked"));
}
