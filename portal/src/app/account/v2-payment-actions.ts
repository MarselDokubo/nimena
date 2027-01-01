"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {paystackTestKey,safeCheckout,initializeTestPayment,verifyTestPayment,caseFeeReference,initializeCaseFeeTestPayment,verifyCaseFeeTestPayment} from "@/lib/v2-paystack";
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

export async function v2CaseFeePayment(form:FormData){
 const id=String(form.get("case_id")||""),version=Number(form.get("version")),kind=String(form.get("kind")||"");
 if(!await currentAccount()||! /^[0-9a-f-]{36}$/i.test(id)||!Number.isSafeInteger(version)||version<1||!["application","admission"].includes(kind))redirect("/");
 const back="/account?workspace=v2&case="+id+"&section=review&result=payment_";
 if(!paystackTestKey())redirect(back+"unavailable");
 const op=form.get("operation");
 if(op==="verify"){
 const ref=String(form.get("reference")||"");if(!caseFeeReference.test(ref))redirect(back+"unavailable");
 const r=await workflowRequest("rpc/v2_case_fee_test_workspace",{p_case:id,p_version:version});const rows=r?.ok?await r.json():null;
 if(!Array.isArray(rows)||!rows.some(x=>x.kind===kind&&x.invoice?.reference===ref))redirect(back+"unavailable");
 redirect(back+await verifyCaseFeeTestPayment(ref));
 }
 if(op!=="reserve")redirect(back+"unavailable");
 const r=await workflowRequest("rpc/v2_case_fee_test_reserve",{p_case:id,p_version:version,p_kind:kind}),p=r?.ok?await r.json():null;
 if(!p)redirect(back+"unavailable");
 if(p.state==="verified")redirect(back+"verified");
 if(p.state==="ready"&&safeCheckout(p.checkout_url))redirect(p.checkout_url);
 if(p.fresh!==true)redirect(back+"pending");
 const url=await initializeCaseFeeTestPayment(p,id,version);
 if(!url)redirect(back+"unavailable");redirect(url);
}
