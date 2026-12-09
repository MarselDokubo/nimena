import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {portalOrigin,paystackReference,verifyTestPayment} from "@/lib/v2-paystack";
export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function GET(request:Request){
 const p=new URL(request.url).searchParams,id=p.get("case")||"",version=Number(p.get("version")),ref=p.get("reference")||"";
 const back=new URL("/account?workspace=v2&view=applications",portalOrigin);
 if(!await currentAccount()||! /^[0-9a-f-]{36}$/i.test(id)||!Number.isSafeInteger(version)||version<1||!paystackReference.test(ref))return Response.redirect(back,303);
 back.searchParams.set("case",id);back.searchParams.set("section","review");
 const r=await workflowRequest("rpc/v2_paystack_test_status",{p_case:id,p_version:version});
 if(r?.ok){const s=await r.json();if(s?.reference===ref)back.searchParams.set("result","payment_"+await verifyTestPayment(ref));}
 return Response.redirect(back,303);
}
