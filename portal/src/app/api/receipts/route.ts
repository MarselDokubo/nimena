import {displayReference} from "@/lib/v2-display-reference";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {receiptPDF} from "@/lib/v2-receipt-pdf";
export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function GET(request:Request){
 const ref=new URL(request.url).searchParams.get("reference")||"";
 if(!/^(NIMFEETEST|NIMSUBTEST)-[a-f0-9]{32}$/.test(ref)||!await currentAccount())return new Response("Not found",{status:404});
 const r=await workflowRequest("rpc/v2_test_receipt",{p_reference:ref});
 if(!r?.ok)return new Response("Not found",{status:404});
 const receipt=await r.json();
 if(!receipt||receipt.reference!==ref||!Number.isSafeInteger(receipt.amount_kobo)||receipt.amount_kobo<=0||receipt.currency!=="NGN")return new Response("Not found",{status:404});
 const bytes=receiptPDF(receipt);
 return new Response(new Uint8Array(bytes).buffer,{headers:{"Content-Type":"application/pdf","Content-Disposition":'attachment; filename="'+displayReference(receipt.receipt).replace(/[^A-Za-z0-9-]/g,"")+'.pdf"',"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff"}});
}
