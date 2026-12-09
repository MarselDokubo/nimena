"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {paystackTestKey,safeCheckout,initializeTestPayment,verifyTestPayment} from "@/lib/v2-paystack";
export async function v2TestPayment(form:FormData){
 const id=String(form.get("case_id")||""),version=Number(form.get("version"));
 if(!await currentAccount()||! /^[0-9a-f-]{36}$/i.test(id)||!Number.isSafeInteger(version)||version<1)redirect("/");
 const back="/account?workspace=v2&case="+id+"&section=review&result=payment_";
 if(!paystackTestKey())redirect(back+"unavailable");
 if(form.get("operation")==="verify"){
 const r=await workflowRequest("rpc/v2_paystack_test_status",{p_case:id,p_version:version});const s=r?.ok?await r.json():null;
 const result=s?.reference?await verifyTestPayment(s.reference):"unavailable";redirect(back+result);
 }
 const r=await workflowRequest("rpc/v2_paystack_test_reserve",{p_case:id,p_version:version});const p=r?.ok?await r.json():null;
 if(!p)redirect(back+"unavailable");
 if(p.state==="verified")redirect(back+"verified");
 if(p.state==="ready"&&safeCheckout(p.checkout_url))redirect(p.checkout_url);
 if(p.fresh!==true)redirect(back+"pending");
 const url=await initializeTestPayment(p,id,version);if(!url)redirect(back+"unavailable");redirect(url);
}
