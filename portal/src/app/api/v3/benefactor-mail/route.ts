import {NextResponse} from "next/server";
import {createHash,createHmac,randomBytes,randomInt} from "node:crypto";
export const runtime="nodejs";
const origin="https://nimena-membership-portal.vercel.app";
const reply=(status:number,state:string,data:Record<string,unknown>={})=>NextResponse.json({state,...data},{status,headers:{"Cache-Control":"no-store","Referrer-Policy":"no-referrer"}});
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const tokenPattern=/^[0-9a-f]{64}$/;
const hash=(s:string)=>createHash("sha256").update(s).digest("hex");
const escapeHtml=(s:string)=>s.replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"} as Record<string,string>)[c]);
const money=(n:number)=>new Intl.NumberFormat("en-NG",{style:"currency",currency:"NGN"}).format(n/100);
const purposeLabel=(v:string)=>({application:"Application fee",admission:"Admission fee",subscription:"Annual subscription"} as Record<string,string>)[v]||"Membership fee";
const template=(heading:string,content:string)=>'<div style="font-family:Arial,sans-serif;max-width:600px;margin:auto;color:#18334f"><div style="background:#09264c;color:white;padding:24px"><h1>NIMENA</h1><p>Nigerian Institution of Marine Engineers and Naval Architects</p></div><div style="padding:24px;border:1px solid #dce3e8"><p>CONTROLLED DEVELOPMENT TEST</p><h2>'+escapeHtml(heading)+'</h2>'+content+'<p>No actual payment or official membership decision is created.</p><p>Membership Secretariat · membership@nimena.org.ng</p></div></div>';
export async function POST(req:Request){
 if(process.env.VERCEL_ENV!=="production")return reply(404,"unavailable");
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,pub=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,secret=process.env.SUPABASE_SECRET_KEY,key=process.env.RESEND_API_KEY,from=process.env.NIMENA_EMAIL_FROM;
 const allow=(process.env.NIMENA_V3_MAIL_ALLOWLIST||"").split(",").map(s=>s.trim().toLowerCase()).filter(Boolean);
 if(url!=="https://ofsnlymotwxncsedxdbg.supabase.co"||!pub||!secret||!key||!from||!allow.length)return reply(503,"unavailable");
 let b:Record<string,unknown>;try{const raw=await req.text();if(raw.length>5000)return reply(400,"invalid");const parsed=JSON.parse(raw);if(!parsed||typeof parsed!=="object"||Array.isArray(parsed))return reply(400,"invalid");b=parsed;}catch{return reply(400,"invalid");}
 const auth=req.headers.get("authorization")||"";
 const rpc=async(name:string,data:Record<string,unknown>,privileged=false)=>fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:privileged?{apikey:secret,...(!secret.startsWith("sb_secret_")?{Authorization:"Bearer "+secret}:{}),"Content-Type":"application/json"}:{apikey:pub,Authorization:auth,"Content-Type":"application/json"},body:JSON.stringify(data),cache:"no-store",signal:AbortSignal.timeout(8000)});
 const guest=async(op:string,p:Record<string,unknown>)=>{const r=await rpc("v3_guest_benefactor",{op,p},true);if(!r.ok)throw Error("guest request failed");return await r.json();};
 const send=async(to:string,subject:string,text:string,html:string,id:string):Promise<string|null>=>{try{const r=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":id},body:JSON.stringify({from,to:[to],subject,text,html}),signal:AbortSignal.timeout(10000)});if(!r.ok)return null;const j=await r.json();return typeof j.id==="string"?j.id:null;}catch{return null;}};
 const op=b.op||"issue";
 if(op==="issue"){
  if(!/^Bearer [A-Za-z0-9._-]{20,8192}$/.test(auth))return reply(401,"unauthorized");
  if(typeof b.case_id!=="string"||typeof b.request_id!=="string"||!uuid.test(b.case_id)||!uuid.test(b.request_id))return reply(400,"invalid");
  const id=b.request_id;
  try{
   const user=await fetch(url+"/auth/v1/user",{headers:{apikey:pub,Authorization:auth},cache:"no-store",signal:AbortSignal.timeout(8000)});
   if(!user.ok)return reply(401,"unauthorized");
   const account=await user.json();if(!account.id||!account.email_confirmed_at||account.is_anonymous)return reply(403,"unauthorized");
   const detail=await rpc("v3_isolated_workspace",{op:"detail",p:{case_id:b.case_id}});
   if(!detail.ok)return reply(403,"unauthorized");
   const d=await detail.json();
   if(d?.case?.owner_id!==account.id||d.case.state!=="test_ready"||!Array.isArray(d.benefactors)||!d.benefactors.some((x:{id:string;state:string;case_revision:number;payer_email:string})=>x.id===id&&x.state==="pending"&&x.case_revision===d.case.revision&&allow.includes(x.payer_email)))return reply(403,"unauthorized");
   const token=randomBytes(32).toString("hex");
   const c=await guest("issue",{id,owner_id:account.id,token_hash:hash(token),allow});
   if(c.state!=="ok")return reply(409,c.state==="not_queued"?"not_queued":"unavailable");
   const link=origin+"/benefactor#"+token;
   const subject="NIMENA | Financial support invitation (test)";
   const text="Financial support requested by "+c.applicant+". Membership: "+c.grade+". "+purposeLabel(c.purpose)+": maximum "+money(c.limit_kobo)+". Reference "+c.reference+". Expires "+c.expires_at+". Review without a membership account: "+link;
   const html=template("Financial support request",'<p>Applicant: <b>'+escapeHtml(String(c.applicant))+'</b></p><p>Membership category: '+escapeHtml(String(c.grade))+'<br>Reference: '+escapeHtml(String(c.reference))+'<br>Fee: '+escapeHtml(purposeLabel(c.purpose))+'<br>Maximum: '+escapeHtml(money(c.limit_kobo))+'<br>Expires: '+escapeHtml(String(c.expires_at))+'</p><p>No NIMENA membership account is required. Verify your email before responding.</p><p><a style="background:#09264c;color:white;padding:12px 18px;display:inline-block;text-decoration:none" href="'+escapeHtml(link)+'">Review support request</a></p>');
   const provider=await send(c.payer_email,subject,text,html,"nimena-v3-guest-"+id);
   const finish=await rpc("v3_mail_finish",{p_id:id,p_provider_id:provider},true);
   if(!finish.ok||await finish.json()!==true)return reply(503,"reconciliation_required");
   return provider?reply(200,"provider_accepted"):reply(502,"delivery_unknown");
  }catch{return reply(503,"unavailable");}
 }
 // Guest operations never accept a destination email address or an applicant ID from the browser.
 if(req.headers.get("origin")!==origin||typeof b.token!=="string"||!tokenPattern.test(b.token))return reply(403,"invalid");
 const tokenHash=hash(b.token),otpHash=(code:string)=>createHmac("sha256",secret).update("nimena-guest-otp:"+tokenHash+":"+code).digest("hex");
 try{
  if(op==="view"){
   const r=await guest("view",{token_hash:tokenHash});
   return r.state==="ok"?reply(200,"ok",{applicant:r.applicant,grade:r.grade,purpose:r.purpose,limit_kobo:r.limit_kobo,reference:r.reference,expires_at:r.expires_at}):reply(410,"invalid");
  }
  if(op==="otp"){
   const code=String(randomInt(0,1000000)).padStart(6,"0");
   const r=await guest("otp",{token_hash:tokenHash,otp_hash:otpHash(code)});
   if(r.state!=="ok")return reply(r.state==="rate_limited"?429:410,r.state);
   if(!allow.includes(r.payer_email))return reply(403,"invalid");
   const provider=await send(r.payer_email,"NIMENA | Your confirmation code","Your NIMENA confirmation code is "+code+". It expires within 10 minutes.",template("Verify your email","<p>Your confirmation code is:</p><p style=\"font-size:28px;font-weight:bold;letter-spacing:4px\">"+code+"</p><p>It expires within 10 minutes. Do not share this code.</p>"),"nimena-v3-otp-"+r.request_id+"-"+r.send_number);
   return provider?reply(200,"code_sent"):reply(502,"delivery_unknown");
  }
  if(op==="respond"){
   if(typeof b.code!=="string"||!/^\d{6}$/.test(b.code)||typeof b.decision!=="string"||!["full","partial","decline"].includes(b.decision)||b.consent!=="yes"||typeof b.relationship!=="string"||typeof b.comments!=="string"||b.comments.length>1000)return reply(400,"invalid_response");
   const amount=typeof b.amount_kobo==="string"&&/^\d{1,11}$/.test(b.amount_kobo)?b.amount_kobo:"";
   if(b.decision==="partial"&&!amount)return reply(400,"invalid_response");
   const r=await guest("respond",{token_hash:tokenHash,otp_hash:otpHash(b.code),decision:b.decision,amount_kobo:amount,consent:"yes",relationship:b.relationship,comments:b.comments});
   if(r.state!=="ok")return reply(400,r.state);
   // Response is already committed. Notification failure never changes the response.
   let accepted=false;
   if(typeof r.applicant_email==="string"&&r.applicant_email){
    const msg="Your financial benefactor has "+(r.decision==="decline"?"declined":"confirmed "+money(r.amount_kobo))+" for "+purposeLabel(r.purpose)+". Sign in to your NIMENA application to review the response. No payment has been collected.";
    accepted=!!await send(r.applicant_email,"NIMENA | Financial support response (test)",msg,template("Benefactor response","<p>"+escapeHtml(msg)+"</p>"),"nimena-v3-guest-notice-"+r.request_id);
   }
   try{await guest("notice",{id:r.request_id,accepted:accepted?"yes":"no"});}catch{/* Remains pending for reconciliation. */}
   return reply(200,"recorded",{decision:r.decision,amount_kobo:r.amount_kobo});
  }
  return reply(400,"invalid");
 }catch{return reply(503,"unavailable");}
}
