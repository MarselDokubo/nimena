import {cookies} from "next/headers";
import {authConfig,sessionCookie} from "@/lib/account-session";
import {revisedEnabled} from "@/lib/v3-isolated";
import {receiptPDF} from "@/lib/v2-receipt-pdf";
export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function GET(req:Request){
 const fail=()=>new Response("Receipt unavailable",{status:404,headers:{"Cache-Control":"no-store"}});
 const c=authConfig(),token=(await cookies()).get(sessionCookie)?.value,ref=new URL(req.url).searchParams.get("reference")||"";
 if(!revisedEnabled()||!c||!token||!/^NIMV3REN-[a-f0-9]{32}$/.test(ref))return fail();
 try{const q=await fetch(c.url+"/rest/v1/rpc/v3_renewal_test_workspace",{method:"POST",headers:{apikey:c.key,Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify({p_op:"receipt",p_reference:ref}),cache:"no-store",signal:AbortSignal.timeout(8000)});if(!q.ok)return fail();const r=await q.json();if(!r||r.reference!==ref||!Number.isSafeInteger(r.amount_kobo)||r.amount_kobo<=0||!["NGN","USD"].includes(r.currency))return fail();
 return new Response(new Uint8Array(receiptPDF(r)).buffer,{headers:{"Content-Type":"application/pdf","Content-Disposition":'attachment; filename="nimena-renewal-'+ref+'.pdf"',"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff"}});
 }catch{return fail();}
}
