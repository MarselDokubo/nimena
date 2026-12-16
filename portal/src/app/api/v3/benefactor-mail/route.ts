import {NextResponse} from "next/server";
export const runtime="nodejs";
const reply=(status:number,state:string)=>NextResponse.json({state},{status,headers:{"Cache-Control":"no-store"}});
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const escapeHtml=(s:string)=>s.replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"} as Record<string,string>)[c]);
export async function POST(req:Request){
 if(process.env.VERCEL_ENV!=="production")return reply(404,"unavailable");
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,pub=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,secret=process.env.SUPABASE_SECRET_KEY,key=process.env.RESEND_API_KEY,from=process.env.NIMENA_EMAIL_FROM,origin=process.env.NIMENA_V3_PREVIEW_ORIGIN;
 const allow=(process.env.NIMENA_V3_MAIL_ALLOWLIST||"").split(",").map(s=>s.trim().toLowerCase()).filter(Boolean);
 if(url!=="https://ofsnlymotwxncsedxdbg.supabase.co"||!pub||!secret||!key||!from||!origin||!allow.length)return reply(503,"unavailable");
 try{const u=new URL(origin);if(u.origin!==origin||u.protocol!=="https:"||!u.hostname.endsWith("-marseldokubos-projects.vercel.app"))return reply(503,"unavailable");}catch{return reply(503,"unavailable")}
 const authorization=req.headers.get("authorization")||"";
 if(!/^Bearer [A-Za-z0-9._-]{20,8192}$/.test(authorization))return reply(401,"unauthorized");
 let body:{case_id?:string;request_id?:string};try{const raw=await req.text();if(raw.length>1000)return reply(400,"invalid");body=JSON.parse(raw);}catch{return reply(400,"invalid")}
 if(!body||typeof body.case_id!=="string"||typeof body.request_id!=="string"||!uuid.test(body.case_id)||!uuid.test(body.request_id))return reply(400,"invalid");
 const id=body.request_id;
 const rpc=async(name:string,data:Record<string,unknown>,privileged=false)=>fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:privileged?{apikey:secret,...(!secret.startsWith("sb_secret_")?{Authorization:"Bearer "+secret}:{}),"Content-Type":"application/json"}:{apikey:pub,Authorization:authorization,"Content-Type":"application/json"},body:JSON.stringify(data),cache:"no-store",signal:AbortSignal.timeout(8000)});
 let claimed=false,provider:string|null=null;
 try{
  const user=await fetch(url+"/auth/v1/user",{headers:{apikey:pub,Authorization:authorization},cache:"no-store",signal:AbortSignal.timeout(8000)});
  if(!user.ok)return reply(401,"unauthorized");
  const account=await user.json();if(!account.id||!account.email_confirmed_at||account.is_anonymous)return reply(403,"unauthorized");
  const detail=await rpc("v3_isolated_workspace",{op:"detail",p:{case_id:body.case_id}});if(!detail.ok)return reply(403,"unauthorized");
  const d=await detail.json();if(d?.case?.owner_id!==account.id||d.case.state!=="test_ready")return reply(403,"unauthorized");
  const item=Array.isArray(d.benefactors)?d.benefactors.find((b:{id:string;state:string;case_revision:number;payer_email:string})=>b.id===id&&b.state==="pending"&&b.case_revision===d.case.revision&&allow.includes(b.payer_email)):null;
  if(!item)return reply(403,"unauthorized");
  const claim=await rpc("v3_mail_claim",{p_id:id,p_allow:allow},true);if(!claim.ok)return reply(503,"claim_failed");
  const c=await claim.json();if(!c||!allow.includes(c.payer_email))return reply(409,"not_queued");
  claimed=true;
  const purpose=({application:"Application fee",admission:"Admission fee",subscription:"Annual subscription"} as Record<string,string>)[c.purpose]||"Membership fee";
  const amount=new Intl.NumberFormat("en-NG",{style:"currency",currency:"NGN"}).format(Number(c.limit_kobo)/100);
  const link=origin+"/account?workspace=revised";
  const text="NIMENA controlled test: financial support requested for "+purpose+". Maximum "+amount+". Sign in to confirm or decline: "+link+". No real payment or official membership decision is created.";
  const html='<div style="font-family:Arial,sans-serif;max-width:600px;margin:auto;color:#18334f"><div style="background:#09264c;color:white;padding:24px"><h1>NIMENA</h1><p>Nigerian Institution of Marine Engineers and Naval Architects</p></div><div style="padding:24px;border:1px solid #dce3e8"><p>CONTROLLED DEVELOPMENT TEST</p><h2>Financial support request</h2><p>You have been nominated to provide limited financial support for a fictional membership application.</p><p><b>Fee category:</b> '+escapeHtml(purpose)+'<br><b>Maximum support:</b> '+escapeHtml(amount)+'</p><p>Sign in using your own authorised account to confirm or decline.</p><p><a style="background:#09264c;color:white;padding:12px 18px;display:inline-block;text-decoration:none" href="'+escapeHtml(link)+'">Review support request</a></p><p>No actual financial obligation, payment or official membership decision is created.</p></div></div>';
  const sent=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"nimena-v3-benefactor-"+id},body:JSON.stringify({from,to:[c.payer_email],subject:"NIMENA | Financial support confirmation (test)",text,html}),signal:AbortSignal.timeout(10000)});
  if(sent.ok){const result=await sent.json();if(typeof result.id==="string")provider=result.id;}
 }catch{if(!claimed)return reply(503,"unavailable");}
 if(claimed){try{const finish=await rpc("v3_mail_finish",{p_id:id,p_provider_id:provider},true);if(!finish.ok||await finish.json()!==true)return reply(503,"reconciliation_required");}catch{return reply(503,"reconciliation_required");}}
 return provider?reply(200,"provider_accepted"):reply(502,"delivery_unknown");
}
