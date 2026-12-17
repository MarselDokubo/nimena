import {NextResponse} from "next/server";
export const runtime="nodejs";
export const maxDuration=30;
// Only report service availability, never credentials or transaction data.
export async function GET(){const ready=process.env.VERCEL_ENV==="production"&&process.env.NEXT_PUBLIC_SUPABASE_URL==="https://ofsnlymotwxncsedxdbg.supabase.co"&&!!process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY&&!!process.env.SUPABASE_SECRET_KEY&&!!process.env.PAYSTACK_SECRET_KEY?.startsWith("sk_test_");return NextResponse.json({state:ready?"available":"unavailable",mode:"sandbox"},{status:ready?200:503,headers:{"Cache-Control":"no-store"}});}
const reply=(status:number,state:string,data:Record<string,unknown>={})=>NextResponse.json({state,...data},{status,headers:{"Cache-Control":"no-store","Referrer-Policy":"no-referrer"}});
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const ref=/^NIMV3TEST-[a-f0-9]{32}$/;
const safe=(x:unknown):x is string=>typeof x==="string"&&/^https:\/\/checkout\.paystack\.com\/[A-Za-z0-9_-]+$/.test(x);
export async function POST(req:Request){
 if(process.env.VERCEL_ENV!=="production")return reply(404,"unavailable");
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,pub=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,secret=process.env.SUPABASE_SECRET_KEY,key=process.env.PAYSTACK_SECRET_KEY;
 if(url!=="https://ofsnlymotwxncsedxdbg.supabase.co"||!pub||!secret||!key?.startsWith("sk_test_"))return reply(503,"unavailable");
 const auth=req.headers.get("authorization")||"";if(!/^Bearer [A-Za-z0-9._-]{20,8192}$/.test(auth))return reply(401,"unavailable");
 let b:Record<string,unknown>;try{const raw=await req.text();if(raw.length>4000)return reply(400,"unavailable");b=JSON.parse(raw);if(!b||typeof b!=="object"||Array.isArray(b))return reply(400,"unavailable");}catch{return reply(400,"unavailable");}
 if(typeof b.case_id!=="string"||!uuid.test(b.case_id)||typeof b.revision!=="number"||!Number.isSafeInteger(b.revision)||b.revision<1||!["reserve","verify"].includes(String(b.op)))return reply(400,"unavailable");
 if(b.op==="verify"&&(typeof b.reference!=="string"||!ref.test(b.reference)))return reply(400,"unavailable");
 const rpc=async(name:string,body:Record<string,unknown>,privileged=false)=>{
  const r=await fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:privileged?{apikey:secret,...(!secret.startsWith("sb_secret_")?{Authorization:"Bearer "+secret}:{}),"Content-Type":"application/json"}:{apikey:pub,Authorization:auth,"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(8000)});return r.ok?await r.json():null;
 };
 if(b.charge_code!==undefined&&(typeof b.charge_code!=="string"||!["","A002","A003","A004","A005","A006","A007","A008","A009","A010","A011","A012","A013","A015","B001","B002","B003","B004","B005"].includes(b.charge_code)))return reply(400,"unavailable");
 const p={case_id:b.case_id,revision:b.revision,reference:b.reference,charge_code:b.charge_code};
 try{
  const user=await fetch(url+"/auth/v1/user",{headers:{apikey:pub,Authorization:auth},cache:"no-store",redirect:"error",signal:AbortSignal.timeout(8000)});
  if(!user.ok)return reply(401,"unavailable");const a=await user.json();if(!a.id||!a.email_confirmed_at||a.is_anonymous)return reply(403,"unavailable");
  const r=await rpc("v3_isolated_workspace",{op:b.op==="reserve"?"payment_test_reserve":"payment_test_status",p});
  if(!r||r.payer_id!==a.id||r.case_id!==b.case_id||r.case_revision!==b.revision||!ref.test(r.reference)||r.currency!=="NGN"||(b.charge_code&&r.charge_code!==b.charge_code)||!Number.isSafeInteger(r.amount_minor)||r.amount_minor<=0||typeof r.payer_email!=="string"||r.payer_email!==String(a.email).toLowerCase())return reply(403,"unavailable");
  if(b.op==="reserve"){
   if(r.state==="verified")return reply(200,"verified");
   if(r.state==="ready"&&safe(r.checkout_url))return reply(200,"ready",{checkout_url:r.checkout_url});
   if(r.fresh!==true)return reply(200,r.state==="init_unknown"?"init_unknown":"pending");
   let checkout:string|null=null;
   try{
    const q=await fetch("https://api.paystack.co/transaction/initialize",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json"},body:JSON.stringify({email:r.payer_email,amount:r.amount_minor,currency:"NGN",reference:r.reference,callback_url:"https://nimena-membership-portal.vercel.app/v3-payment-return",metadata:{purpose:"NIMENA V3 sandbox; no actual membership fee or admission"}}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(10000)});
    const j=await q.json();if(q.ok&&j.status===true&&j.data?.reference===r.reference&&safe(j.data.authorization_url))checkout=j.data.authorization_url;
   }catch{}
   const saved=await rpc("v3_payment_test_finish",{p_reference:r.reference,p_url:checkout},true);
   return saved===true&&checkout?reply(200,"ready",{checkout_url:checkout}):reply(503,"init_unknown");
  }
  const q=await fetch("https://api.paystack.co/transaction/verify/"+encodeURIComponent(r.reference),{headers:{Authorization:"Bearer "+key},cache:"no-store",redirect:"error",signal:AbortSignal.timeout(10000)});
  const j=await q.json(),d=j.data;if(!q.ok||j.status!==true||d?.reference!==r.reference||d.domain!=="test")return reply(503,"unavailable");
  if(!["success","reversed","failed","abandoned"].includes(d.status))return reply(200,"pending");
  if(d.amount!==r.amount_minor||d.currency!=="NGN"||String(d.customer?.email).toLowerCase()!==r.payer_email||!/^\d+$/.test(String(d.id))||(d.status==="success"&&typeof d.paid_at!=="string"))return reply(409,"unavailable");
  const saved=await rpc("v3_payment_test_record",{p_reference:r.reference,p_provider_id:String(d.id),p_amount:d.amount,p_currency:d.currency,p_domain:d.domain,p_status:d.status,p_email:d.customer.email,p_paid_at:d.paid_at||null},true);
  return saved===true?reply(200,d.status==="success"?"verified":d.status):reply(503,"unavailable");
 }catch{return reply(503,"unavailable");}
}
