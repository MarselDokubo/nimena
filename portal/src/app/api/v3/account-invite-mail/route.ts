import {NextResponse} from "next/server";
import {createHash} from "node:crypto";
export const runtime="nodejs";
export const maxDuration=30;
const preview="https://nimena-membership-portal-git-stag-f78517-marseldokubos-projects.vercel.app";
const response=(state:string,status=200)=>NextResponse.json({state},{status,headers:{"Cache-Control":"no-store","Referrer-Policy":"no-referrer"}});
const esc=(s:string)=>s.replace(/[&<>"']/g,c=>(({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"} as Record<string,string>)[c]||c));
const names:Record<string,string>={applicant:"Membership Applicant",benefactor:"Financial Benefactor",secretariat:"Secretariat",committee:"Membership Committee Reviewer",committee_chair:"Membership Committee Chairman",board:"Board of Fellows Reviewer",board_chair:"Board of Fellows Chairman",national_chair:"National Chairman",council:"Council",council_chair:"Chairman in Council",finance:"Finance Officer",auditor:"Auditor"};
export async function POST(req:Request){
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,pub=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,secret=process.env.SUPABASE_SECRET_KEY,key=process.env.RESEND_API_KEY,from=process.env.NIMENA_EMAIL_FROM;
 if(process.env.VERCEL_ENV!=="production"||url!=="https://ofsnlymotwxncsedxdbg.supabase.co"||!pub||!secret||!key||!from)return response("unavailable",503);
 const auth=req.headers.get("authorization")||"";if(!/^Bearer [A-Za-z0-9._-]{20,8192}$/.test(auth))return response("unauthorized",401);
 let b;try{const raw=await req.text();if(raw.length>1000)return response("invalid",400);b=JSON.parse(raw);}catch{return response("invalid",400);}
 if(!b||typeof b.id!=="string"||!/^[0-9a-f-]{36}$/i.test(b.id)||typeof b.token!=="string"||!/^[a-f0-9]{64}$/.test(b.token))return response("invalid",400);
 try{
 const claim=await fetch(url+"/rest/v1/rpc/v3_isolated_workspace",{method:"POST",headers:{apikey:pub,Authorization:auth,"Content-Type":"application/json"},body:JSON.stringify({op:"account_invite_mail_claim",p:{id:b.id,token_hash:createHash("sha256").update(b.token).digest("hex")}}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(8000)});
 if(!claim.ok)return response("unauthorized",403);
 const r=await claim.json();if(!r||r.id!==b.id||typeof r.email!=="string"||!names[r.office||r.role])return response("unavailable",409);
 const share=process.env.NIMENA_V3_INVITE_SHARE_TOKEN||"",role=names[r.office||r.role],link=preview+"/auth/invite"+(/^[A-Za-z0-9_-]{16,128}$/.test(share)?"?vercel-share="+encodeURIComponent(share):"")+"#"+b.token;
 const subject="NIMENA | Activate your account";
 const message="You have been invited to access NIMENA Member Services as "+role+". Open your private activation link and choose your own password. This invitation expires in seven days. Institutional access requires MFA. Access is for the controlled evaluation and does not confer official membership or institutional office. "+link;
 const html='<div style="max-width:600px;margin:auto;font-family:Arial,sans-serif;color:#19334d"><div style="padding:24px;background:#0b2949;color:white"><h1>NIMENA</h1><p>Nigerian Institution of Marine Engineers and Naval Architects</p></div><div style="padding:24px;border:1px solid #dce5eb"><h2>Activate your account</h2><p>You have been invited as <strong>'+esc(role)+'</strong>.</p><p>Choose your own password and verify your email. Institutional access requires MFA.</p><p><a style="display:inline-block;padding:14px 20px;background:#0b2949;color:white;text-decoration:none;border-radius:6px" href="'+esc(link)+'">Activate account</a></p><p>This private link expires in seven days. Do not forward it. Access is for controlled evaluation and does not confer official membership or institutional office.</p><p>NIMENA Membership Secretariat</p></div></div>';
 let provider:string|null=null;
 try{const sent=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"nimena-account-invite-"+r.id},body:JSON.stringify({from,to:[r.email],subject,text:message,html}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(10000)});if(sent.ok){const j=await sent.json();if(typeof j.id==="string"&&j.id)provider=j.id;}}catch{}
 const finish=await fetch(url+"/rest/v1/rpc/v3_account_invite_mail_finish",{method:"POST",headers:{apikey:secret,...(!secret.startsWith("sb_secret_")?{Authorization:"Bearer "+secret}:{}),"Content-Type":"application/json"},body:JSON.stringify({p_id:r.id,p_provider:provider}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(8000)});
 if(!finish.ok||await finish.json()!==true)return response("delivery_unknown",503);
 return response(provider?"provider_accepted":"delivery_unknown",provider?200:502);
 }catch{return response("unavailable",503);}
}
