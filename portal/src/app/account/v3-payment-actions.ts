"use server";
import {redirect} from "next/navigation";
import {cookies} from "next/headers";
import {currentAccount,sessionCookie} from "@/lib/account-session";
import {revisedEnabled} from "@/lib/v3-isolated";
export async function v3PaymentAction(form:FormData){
 const a=await currentAccount(),token=(await cookies()).get(sessionCookie)?.value,id=String(form.get("case_id")||""),revision=Number(form.get("revision")),op=String(form.get("operation")||"");
 if(!revisedEnabled()||!a?.roles.some(r=>r==="v3_applicant"||r==="v3_nominator")||!token||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)||!Number.isSafeInteger(revision)||revision<1||!["reserve","verify"].includes(op))redirect("/");
 const back="/account?workspace=revised&case="+id+"&result=payment_";let data:Record<string,unknown>|null=null;
 try{const r=await fetch("https://nimena-membership-portal.vercel.app/api/v3/paystack-test",{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify({case_id:id,revision,op,charge_code:String(form.get("charge_code")||""),reference:String(form.get("reference")||"")}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(30000)});data=await r.json();}catch{}
 if(typeof data?.checkout_url==="string"&&/^https:\/\/checkout\.paystack\.com\/[A-Za-z0-9_-]+$/.test(data.checkout_url))redirect(data.checkout_url);
 const state=typeof data?.state==="string"&&["verified","ready","pending","unavailable","reversed","failed","abandoned","init_unknown"].includes(data.state)?data.state:"unavailable";
 redirect(back+state+"#payment-test");
}
