import "server-only";
import {authConfig} from "@/lib/account-session";
export const paystackReference=/^NIMTEST-[a-f0-9]{32}$/;
export const portalOrigin="https://nimena-membership-portal.vercel.app";
export function paystackTestKey(){const k=process.env.PAYSTACK_SECRET_KEY;return process.env.NIMENA_V2_ENABLED==="true"&&k?.startsWith("sk_test_")?k:null;}
async function serviceRpc(name:string,body:Record<string,unknown>){
 const config=authConfig(),secret=process.env.SUPABASE_SECRET_KEY;
 if(!config||!secret?.startsWith("sb_secret_"))return null;
 try{const r=await fetch(config.url+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:secret,"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",signal:AbortSignal.timeout(8000)});return r.ok?await r.json():null;}catch{return null;}
}
export function safeCheckout(value:unknown):value is string{return typeof value==="string"&&/^https:\/\/checkout\.paystack\.com\/[A-Za-z0-9_-]+$/.test(value);}
export async function initializeTestPayment(p:{reference:string;amount_kobo:number;currency:string;email:string},caseId:string,version:number){
 const key=paystackTestKey();if(!key||!paystackReference.test(p.reference)||p.amount_kobo!==10000||p.currency!=="NGN")return null;
 let checkout:string|null=null;
 try{
 const r=await fetch("https://api.paystack.co/transaction/initialize",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({email:p.email,amount:p.amount_kobo,currency:p.currency,reference:p.reference,callback_url:portalOrigin+"/api/paystack/callback?case="+encodeURIComponent(caseId)+"&version="+version,metadata:{purpose:"NIMENA controlled payment test; not membership fees"}}),cache:"no-store",signal:AbortSignal.timeout(10000)});
 const x=await r.json();if(r.ok&&x.status===true&&x.data?.reference===p.reference&&safeCheckout(x.data.authorization_url))checkout=x.data.authorization_url;
 }catch{}
 const saved=await serviceRpc("v2_paystack_test_finish_init",{p_reference:p.reference,p_url:checkout});return saved===true?checkout:null;
}
export async function verifyTestPayment(reference:string){
 const key=paystackTestKey();if(!key||!paystackReference.test(reference))return "unavailable";
 try{
 const r=await fetch("https://api.paystack.co/transaction/verify/"+encodeURIComponent(reference),{headers:{Authorization:"Bearer "+key},cache:"no-store",signal:AbortSignal.timeout(10000)});
 const x=await r.json(),d=x.data;if(!r.ok||x.status!==true||!d||d.reference!==reference||d.domain!=="test")return "unavailable";
 if(d.status!=="success"&&d.status!=="reversed")return "pending";
 if(!Number.isSafeInteger(d.amount)||typeof d.currency!=="string"||typeof d.customer?.email!=="string"||!/^\d+$/.test(String(d.id))||(d.status==="success"&&typeof d.paid_at!=="string"))return "unavailable";
 const recorded=await serviceRpc("v2_paystack_test_record",{p_reference:reference,p_provider_id:String(d.id),p_amount:d.amount,p_currency:d.currency,p_domain:d.domain,p_status:d.status,p_email:d.customer.email,p_paid_at:d.paid_at||null});
 return recorded===true?(d.status==="success"?"verified":"reversed"):"unavailable";
 }catch{return "unavailable";}
}

export const subscriptionReference=/^NIMSUBTEST-[a-f0-9]{32}$/;
export async function initializeSubscriptionTestPayment(p:{reference:string;amount_kobo:number;currency:string;email:string}){
 const key=paystackTestKey();if(!key||!subscriptionReference.test(p.reference)||!Number.isSafeInteger(p.amount_kobo)||p.amount_kobo<=0||p.currency!=="NGN")return null;
 let checkout:string|null=null;
 try{
 const r=await fetch("https://api.paystack.co/transaction/initialize",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({email:p.email,amount:p.amount_kobo,currency:p.currency,reference:p.reference,callback_url:portalOrigin+"/api/paystack/callback?subscription=1",metadata:{purpose:"NIMENA sandbox annual subscription; no actual dues or financial clearance"}}),cache:"no-store",signal:AbortSignal.timeout(10000)});
 const x=await r.json();if(r.ok&&x.status===true&&x.data?.reference===p.reference&&safeCheckout(x.data.authorization_url))checkout=x.data.authorization_url;
 }catch{}
 const saved=await serviceRpc("v2_subscription_test_finish_init",{p_reference:p.reference,p_url:checkout});
 return saved===true?checkout:null;
}
export async function verifySubscriptionTestPayment(reference:string){
 const key=paystackTestKey();if(!key||!subscriptionReference.test(reference))return "unavailable";
 try{
 const r=await fetch("https://api.paystack.co/transaction/verify/"+encodeURIComponent(reference),{headers:{Authorization:"Bearer "+key},cache:"no-store",signal:AbortSignal.timeout(10000)});
 const x=await r.json(),d=x.data;
 if(!r.ok||x.status!==true||!d||d.reference!==reference||d.domain!=="test")return "unavailable";
 if(!["success","reversed","failed","abandoned"].includes(d.status))return "pending";
 if(!Number.isSafeInteger(d.amount)||d.currency!=="NGN"||typeof d.customer?.email!=="string"||!/^\d+$/.test(String(d.id))||(d.status==="success"&&typeof d.paid_at!=="string"))return "unavailable";
 const recorded=await serviceRpc("v2_subscription_test_record",{p_reference:reference,p_provider_id:String(d.id),p_amount:d.amount,p_currency:d.currency,p_domain:d.domain,p_status:d.status,p_email:d.customer.email,p_paid_at:d.paid_at||null});
 return recorded===true?(d.status==="success"?"verified":d.status):"unavailable";
 }catch{return "unavailable";}
}

export const caseFeeReference=/^NIMFEETEST-[a-f0-9]{32}$/;
export async function initializeCaseFeeTestPayment(p:{reference:string;amount_kobo:number;currency:string;email:string},caseId:string,version:number){
 const key=paystackTestKey();if(!key||!caseFeeReference.test(p.reference)||!Number.isSafeInteger(p.amount_kobo)||p.amount_kobo<=0||p.currency!=="NGN")return null;
 let checkout:string|null=null;
 try{
 const r=await fetch("https://api.paystack.co/transaction/initialize",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({email:p.email,amount:p.amount_kobo,currency:p.currency,reference:p.reference,callback_url:portalOrigin+"/api/paystack/callback?fee=1&case="+encodeURIComponent(caseId)+"&version="+version,metadata:{purpose:"NIMENA sandbox application or admission fee; no actual membership payment or approval"}}),cache:"no-store",signal:AbortSignal.timeout(10000)});
 const x=await r.json();if(r.ok&&x.status===true&&x.data?.reference===p.reference&&safeCheckout(x.data.authorization_url))checkout=x.data.authorization_url;
 }catch{}
 const saved=await serviceRpc("v2_case_fee_test_finish_init",{p_reference:p.reference,p_url:checkout});return saved===true?checkout:null;
}
export async function verifyCaseFeeTestPayment(reference:string){
 const key=paystackTestKey();if(!key||!caseFeeReference.test(reference))return "unavailable";
 try{
 const r=await fetch("https://api.paystack.co/transaction/verify/"+encodeURIComponent(reference),{headers:{Authorization:"Bearer "+key},cache:"no-store",signal:AbortSignal.timeout(10000)});
 const x=await r.json(),d=x.data;
 if(!r.ok||x.status!==true||!d||d.reference!==reference||d.domain!=="test")return "unavailable";
 if(!["success","reversed","failed","abandoned"].includes(d.status))return "pending";
 if(!Number.isSafeInteger(d.amount)||d.currency!=="NGN"||typeof d.customer?.email!=="string"||!/^\d+$/.test(String(d.id))||(d.status==="success"&&typeof d.paid_at!=="string"))return "unavailable";
 const saved=await serviceRpc("v2_case_fee_test_record",{p_reference:reference,p_provider_id:String(d.id),p_amount:d.amount,p_currency:d.currency,p_domain:d.domain,p_status:d.status,p_email:d.customer.email,p_paid_at:d.paid_at||null});return saved===true?(d.status==="success"?"verified":d.status):"unavailable";
 }catch{return "unavailable";}
}
