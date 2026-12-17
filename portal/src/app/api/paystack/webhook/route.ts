import {v3TestReference,verifyV3Provider} from "@/lib/v3-provider-verification";
import {createHmac,timingSafeEqual} from "node:crypto";
import {paystackTestKey,paystackReference,verifyTestPayment,subscriptionReference,verifySubscriptionTestPayment,caseFeeReference,verifyCaseFeeTestPayment} from "@/lib/v2-paystack";
export const runtime="nodejs";
export const maxDuration=30;
export async function POST(request:Request){
 const key=paystackTestKey();if(!key)return new Response("Unavailable",{status:503});
 const sig=request.headers.get("x-paystack-signature")||"";
 if(!/^[0-9a-f]{128}$/i.test(sig))return new Response("Unauthorized",{status:401});
 const bytes=Buffer.from(await request.arrayBuffer());if(bytes.length>262144)return new Response("Too large",{status:413});
 const expected=createHmac("sha512",key).update(bytes).digest();
 if(!timingSafeEqual(Buffer.from(sig,"hex"),expected))return new Response("Unauthorized",{status:401});
 let e;try{e=JSON.parse(bytes.toString("utf8"));}catch{return new Response("Invalid event",{status:400});}
 if(e.event==="charge.success"&&typeof e.data?.reference==="string"&&v3TestReference.test(e.data.reference)){const state=await verifyV3Provider(e.data.reference);return new Response(state==="verified"?"OK":"Verification pending",{status:state==="verified"?200:503});}
 if(e.event!=="charge.success"||typeof e.data?.reference!=="string"||!(paystackReference.test(e.data.reference)||subscriptionReference.test(e.data.reference)||caseFeeReference.test(e.data.reference)))return new Response("OK");
 const result=caseFeeReference.test(e.data.reference)?await verifyCaseFeeTestPayment(e.data.reference):subscriptionReference.test(e.data.reference)?await verifySubscriptionTestPayment(e.data.reference):await verifyTestPayment(e.data.reference);
 return new Response(["verified","reversed"].includes(result)?"OK":"Verification pending",{status:["verified","reversed"].includes(result)?200:503});
}
