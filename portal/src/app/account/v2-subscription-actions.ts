"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {paystackTestKey,safeCheckout,subscriptionReference,initializeSubscriptionTestPayment,verifySubscriptionTestPayment} from "@/lib/v2-paystack";
export async function subscriptionTestAction(form:FormData){
 const back="/account?workspace=v2&view=subscriptions&result=subscription_";
 const account=await currentAccount();
 if(!account||account.aal!=="aal2"||!paystackTestKey())redirect(back+"unavailable");
 const op=form.get("operation");
 if(op==="verify"){
 const ref=String(form.get("reference")||"");
 if(!subscriptionReference.test(ref))redirect(back+"unavailable");
 const r=await workflowRequest("rpc/v2_subscription_test_status",{p_reference:ref});
 const rows=r?.ok?await r.json():null;
 if(!Array.isArray(rows)||!rows.some(x=>x.reference===ref))redirect(back+"unavailable");
 redirect(back+await verifySubscriptionTestPayment(ref));
 }
 if(op!=="reserve")redirect(back+"unavailable");
 const r=await workflowRequest("rpc/v2_subscription_test_reserve",{}),p=r?.ok?await r.json():null;
 if(!p)redirect(back+"unavailable");
 if(p.state==="verified")redirect(back+"verified");
 if(p.state==="ready"&&safeCheckout(p.checkout_url))redirect(p.checkout_url);
 if(p.fresh!==true)redirect(back+"pending");
 const url=await initializeSubscriptionTestPayment(p);
 if(!url)redirect(back+"unavailable");
 redirect(url);
}
