import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {portalOrigin,paystackReference,verifyTestPayment,subscriptionReference,verifySubscriptionTestPayment,caseFeeReference,verifyCaseFeeTestPayment} from "@/lib/v2-paystack";
export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function GET(request:Request){
 const p=new URL(request.url).searchParams,id=p.get("case")||"",version=Number(p.get("version")),ref=p.get("reference")||"";
 if(p.get("subscription")==="1"){const target=new URL("/account?workspace=v2&view=subscriptions",portalOrigin);if(await currentAccount()&&subscriptionReference.test(ref)){const r=await workflowRequest("rpc/v2_subscription_test_status",{p_reference:ref});const rows=r?.ok?await r.json():null;if(Array.isArray(rows)&&rows.some(x=>x.reference===ref))target.searchParams.set("result","subscription_"+await verifySubscriptionTestPayment(ref));}return Response.redirect(target,303);}
 if(p.get("fee")==="1"){const target=new URL("/account?workspace=v2&view=applications",portalOrigin);if(await currentAccount()&&/^[0-9a-f-]{36}$/i.test(id)&&Number.isSafeInteger(version)&&version>0&&caseFeeReference.test(ref)){target.searchParams.set("case",id);target.searchParams.set("section","review");const r=await workflowRequest("rpc/v2_case_fee_test_workspace",{p_case:id,p_version:version});const rows=r?.ok?await r.json():null;if(Array.isArray(rows)&&rows.some(x=>x.invoice?.reference===ref)){const result=await verifyCaseFeeTestPayment(ref);target.searchParams.set("result","payment_"+result);target.hash="application-fees";}}return Response.redirect(target,303);}
 const back=new URL("/account?workspace=v2&view=applications",portalOrigin);
 if(!await currentAccount()||! /^[0-9a-f-]{36}$/i.test(id)||!Number.isSafeInteger(version)||version<1||!paystackReference.test(ref))return Response.redirect(back,303);
 back.searchParams.set("case",id);back.searchParams.set("section","review");
 const r=await workflowRequest("rpc/v2_paystack_test_status",{p_case:id,p_version:version});
 if(r?.ok){const s=await r.json();if(s?.reference===ref)back.searchParams.set("result","payment_"+await verifyTestPayment(ref));}
 return Response.redirect(back,303);
}
