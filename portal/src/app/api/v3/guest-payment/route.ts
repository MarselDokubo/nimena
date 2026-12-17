import {createHash,createHmac,randomBytes,randomInt} from "node:crypto";
import {NextResponse} from "next/server";
import {verifyV3Provider,v3TestReference} from "@/lib/v3-provider-verification";
import {receiptPDF} from "@/lib/v2-receipt-pdf";
export const runtime="nodejs";
export const maxDuration=30;
const origin="https://nimena-membership-portal.vercel.app";
const hash=(s:string)=>createHash("sha256").update(s).digest("hex");
const hex=/^[0-9a-f]{64}$/;
const reply=(state:string,data:Record<string,unknown>={},status=200)=>NextResponse.json({state,...data},{status,headers:{"Cache-Control":"no-store","Referrer-Policy":"no-referrer"}});
export async function POST(req:Request){
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,secret=process.env.SUPABASE_SECRET_KEY,key=process.env.PAYSTACK_SECRET_KEY,mail=process.env.RESEND_API_KEY,from=process.env.NIMENA_EMAIL_FROM;
 const allow=(process.env.NIMENA_V3_MAIL_ALLOWLIST||"").split(",").map(x=>x.trim().toLowerCase()).filter(Boolean);
 if(process.env.VERCEL_ENV!=="production"||process.env.NIMENA_V3_GUEST_PAYMENT_ENABLED!=="true"||req.headers.get("origin")!==origin||url!=="https://ofsnlymotwxncsedxdbg.supabase.co"||!secret||!key?.startsWith("sk_test_")||!mail||!from||!allow.length)return reply("unavailable",{},503);
 let b:Record<string,unknown>;try{const raw=await req.text();if(raw.length>4000)return reply("invalid",{},400);b=JSON.parse(raw);if(!b||typeof b!=="object"||Array.isArray(b))return reply("invalid",{},400);}catch{return reply("invalid",{},400);}
 const op=String(b.op||"");
 const rpc=async(name:string,body:Record<string,unknown>)=>{const r=await fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:secret,...(!secret.startsWith("sb_secret_")?{Authorization:"Bearer "+secret}:{}),"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(8000)});return r.ok?await r.json():null;};
 const call=(p:Record<string,unknown>)=>rpc("v3_guest_payment",{op,p:{...p,allow}});
 try{
 if(op==="otp"||op==="authenticate"){
 if(typeof b.token!=="string"||!hex.test(b.token))return reply("invalid",{},400);
 const token_hash=hash(b.token),otpHash=(code:string)=>createHmac("sha256",secret).update("nimena-guest-payment:"+token_hash+":"+code).digest("hex");
 if(op==="otp"){
 const code=String(randomInt(0,1000000)).padStart(6,"0"),r=await call({token_hash,otp_hash:otpHash(code)});
 if(r?.state!=="ok"||!allow.includes(r.email))return reply(r?.state||"invalid",{},400);
 const sent=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+mail,"Content-Type":"application/json","Idempotency-Key":"nimena-guest-pay-otp-"+r.request_id+"-"+r.send_number},body:JSON.stringify({from,to:[r.email],subject:"NIMENA | Sandbox payment verification code",text:"Your sandbox payment access code is "+code+". It expires in 10 minutes. Do not share it."}),redirect:"error",signal:AbortSignal.timeout(8000)});
 return reply(sent.ok?"code_sent":"delivery_unknown");
 }
 if(typeof b.code!=="string"||!/^\d{6}$/.test(b.code))return reply("invalid",{},400);
 const session=randomBytes(32).toString("hex"),r=await call({token_hash,otp_hash:otpHash(b.code),new_session_hash:hash(session)});
 return r?.state==="ok"?reply("authenticated",{session}):reply(r?.state||"invalid",{},400);
 }
 if(typeof b.session!=="string"||!hex.test(b.session)||!["status","reserve","verify","receipt"].includes(op))return reply("invalid",{},400);
 if(["verify","receipt"].includes(op)&&(typeof b.reference!=="string"||!v3TestReference.test(b.reference)))return reply("invalid",{},400);
 const r=await call({session_hash:hash(b.session),reference:b.reference});
 if(!r)return reply("unavailable",{},403);
 if(op==="status"){const {state,...rest}=r;return reply(state,rest);}
 if(op==="receipt"){if(!Number.isSafeInteger(r.amount_kobo)||r.amount_kobo<=0||r.reference!==b.reference)return reply("unavailable",{},403);
 return new Response(new Uint8Array(receiptPDF(r)).buffer,{headers:{"Content-Type":"application/pdf","Content-Disposition":'attachment; filename="nimena-sandbox-receipt.pdf"',"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff"}});
 }
 if(!v3TestReference.test(r.reference)||!r.guest_request_id||!allow.includes(r.payer_email)||!Number.isSafeInteger(r.amount_minor)||r.amount_minor<=0||r.currency!=="NGN")return reply("unavailable",{},403);
 if(op==="verify")return reply(await verifyV3Provider(r.reference));
 const safe=(x:unknown):x is string=>typeof x==="string"&&/^https:\/\/checkout\.paystack\.com\/[A-Za-z0-9_-]+$/.test(x);
 if(r.state==="ready"&&safe(r.checkout_url))return reply("ready",{checkout_url:r.checkout_url});
 if(r.fresh!==true)return reply(r.state==="init_unknown"?"init_unknown":"pending");
 let checkout:string|null=null;try{
 const q=await fetch("https://api.paystack.co/transaction/initialize",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({email:r.payer_email,amount:r.amount_minor,currency:r.currency,reference:r.reference,callback_url:origin+"/benefactor-payment",metadata:{purpose:"NIMENA V3 guest sandbox contribution"}}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(10000)});
 const j=await q.json();if(q.ok&&j.status===true&&j.data?.reference===r.reference&&safe(j.data.authorization_url))checkout=j.data.authorization_url;
 }catch{}
 const saved=await rpc("v3_payment_test_finish",{p_reference:r.reference,p_url:checkout});
 return saved===true&&checkout?reply("ready",{checkout_url:checkout}):reply("init_unknown",{},503);
 }catch{return reply("unavailable",{},503);}
}
