"use server";
import {redirect} from "next/navigation";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
import {currentAccount} from "@/lib/account-session";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function verifyCM3(form:FormData){
 const a=await currentAccount(),id=String(form.get("case_id")||""),rev=Number(form.get("revision")),rid=String(form.get("report_id")||""),anchor=String(form.get("anchor_id")||""),ids=form.getAll("service_id").map(String);
 if(!revisedEnabled()||a?.aal!=="aal2"||!a.roles.includes("v3_reviewer")||!uuid.test(id)||!uuid.test(rid)||!uuid.test(anchor)||!Number.isSafeInteger(rev)||rev<1||!ids.length||ids.length>200||ids.some(x=>!uuid.test(x)))redirect("/account?workspace=revised&result=blocked");
 const r=await revisedRequest("cm3_verify",{case_id:id,revision:rev,report_id:rid,anchor_id:anchor,service_ids:ids,reason:String(form.get("reason")||""),working_checked:form.get("working_checked"),conflict_free:form.get("conflict_free")});
 redirect("/account?workspace=revised&case="+id+"&result="+(r?.id?"saved":"blocked")+"#cm3-calculator");
}
