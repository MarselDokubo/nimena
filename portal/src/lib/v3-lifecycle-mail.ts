import "server-only";
import {authConfig} from "@/lib/account-session";
const labels:Record<string,string>={application_received:"Application received",correction_requested:"Application requires corrections",sponsor_request:"Professional endorsement requested",sponsor_endorsed:"Professional endorsement recorded",sponsor_declined:"Professional sponsorship response",sponsor_withdrawn:"Professional endorsement update",sponsor_clarification_required:"Application clarification requested",benefactor_confirmed:"Financial support confirmation",benefactor_declined:"Financial support response",benefactor_revoked:"Financial support request update",office_assigned:"Institutional assignment",office_action_required:"Institutional action required",payment_verified:"Sandbox payment verified",payment_reversed:"Sandbox payment reversed",certificate_review_requested:"Certificate draft review requested"};
export async function deliverV3LifecycleMail(){
 const cfg=authConfig(),secret=process.env.SUPABASE_SECRET_KEY,key=process.env.RESEND_API_KEY,from=process.env.NIMENA_EMAIL_FROM,origin=process.env.NIMENA_V3_AUTH_ORIGIN||process.env.NIMENA_V3_PREVIEW_ORIGIN||"";
 const allow=[...new Set((process.env.NIMENA_V3_MAIL_ALLOWLIST||"").split(",").map(s=>s.trim().toLowerCase()).filter(Boolean))];
 if(process.env.VERCEL_ENV!=="production"||process.env.NIMENA_V3_LIFECYCLE_MAIL_ENABLED!=="true"||!cfg||!secret||!key||!from||!allow.length||!/^https:\/\/nimena-membership-portal-[a-z0-9-]+-marseldokubos-projects\.vercel\.app$/.test(origin))return;
 const rpc=async(name:string,body:Record<string,unknown>)=>fetch(cfg.url+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:secret,...(!secret.startsWith("sb_secret_")?{Authorization:"Bearer "+secret}:{}),"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(8000)});
 try{
 const r=await rpc("v3_lifecycle_mail_claim",{p_allow:allow});if(!r.ok)return;
 const jobs=await r.json();if(!Array.isArray(jobs))return;
 await Promise.all(jobs.map(async j=>{
 if(typeof j.id!=="string"||!/^[0-9a-f-]{36}$/i.test(j.id)||typeof j.email!=="string"||!allow.includes(j.email))return;
 let provider:string|null=null;
 try{
 const label=labels[String(j.kind)]||"Membership application update";
 const text=label+".\n\nA controlled NIMENA test record has changed. Sign in to your own account to check the current details: "+origin+"/account?workspace=revised&view=notices\n\nThis message is a test notification only. No official membership decision or financial obligation is established.\n\nNIMENA Membership Secretariat";
 const response=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"nimena-v3-notice/"+j.id},body:JSON.stringify({from,to:[j.email],subject:"NIMENA | "+label+" (test)",text,reply_to:"membership@nimena.org.ng"}),signal:AbortSignal.timeout(8000),redirect:"error"});
 if(response.ok){const result=await response.json();if(typeof result.id==="string"&&result.id)provider=result.id;}
 }catch{}
 await rpc("v3_lifecycle_mail_finish",{p_id:j.id,p_provider:provider}).catch(()=>null);
 }));
 }catch{console.error("V3 lifecycle mail unavailable");}
}
