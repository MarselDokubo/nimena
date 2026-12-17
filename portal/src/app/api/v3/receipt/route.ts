import {currentAccount} from "@/lib/account-session";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
import {receiptPDF} from "@/lib/v2-receipt-pdf";
export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function GET(req:Request){
 const fail=()=>new Response("Receipt unavailable",{status:404,headers:{"Cache-Control":"no-store"}});
 const ref=new URL(req.url).searchParams.get("reference")||"";
 if(!revisedEnabled()||!/^NIMV3TEST-[a-f0-9]{32}$/.test(ref)||!await currentAccount())return fail();
 const r=await revisedRequest("sandbox_receipt",{reference:ref});
 if(!r||r.reference!==ref||typeof r.receipt!=="string"||!Number.isSafeInteger(r.amount_kobo)||r.amount_kobo<=0||r.currency!=="NGN"||typeof r.paid_at!=="string"||typeof r.grade!=="string")return fail();
 return new Response(new Uint8Array(receiptPDF(r)).buffer,{headers:{"Content-Type":"application/pdf","Content-Disposition":'attachment; filename="nimena-test-receipt-'+ref+'.pdf"',"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff"}});
}
