import {timingSafeEqual} from "node:crypto";
export const runtime="nodejs";
export const maxDuration=30;
type Job={id:string;lease:string;kind:string;email:string;membership_number:string;period_start:string;period_end:string;amount_minor:number;currency:string;invoice_id:string};
const reply=(status:number)=>new Response(null,{status,headers:{"Cache-Control":"no-store"}});
export async function GET(){const ready=process.env.VERCEL_ENV==="production"&&process.env.NEXT_PUBLIC_SUPABASE_URL==="https://ofsnlymotwxncsedxdbg.supabase.co"&&!!process.env.SUPABASE_SECRET_KEY&&!!process.env.RESEND_API_KEY&&!!process.env.NIMENA_EMAIL_FROM&&(process.env.NIMENA_MAIL_SCHEDULER_SECRET?.length||0)>=32;return Response.json({state:ready?"available":"unavailable",mode:"sandbox"},{status:ready?200:503,headers:{"Cache-Control":"no-store"}});}
export async function POST(request:Request){
 const token=process.env.NIMENA_MAIL_SCHEDULER_SECRET,url=process.env.NEXT_PUBLIC_SUPABASE_URL,secret=process.env.SUPABASE_SECRET_KEY,key=process.env.RESEND_API_KEY,from=process.env.NIMENA_EMAIL_FROM;
 if(process.env.VERCEL_ENV!=="production"||url!=="https://ofsnlymotwxncsedxdbg.supabase.co"||!token||token.length<32||!secret||!key||!from)return reply(503);
 const expected=Buffer.from("Bearer "+token),actual=Buffer.from(request.headers.get("authorization")||"");
 if(expected.length!==actual.length||!timingSafeEqual(expected,actual))return reply(401);
 const rpc=(name:string,body:Record<string,unknown>)=>fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:secret,...(!secret.startsWith("sb_secret_")?{Authorization:"Bearer "+secret}:{}),"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(8000)});
 try{
 const q=await rpc("v3_claim_renewal_test_mail",{});if(!q.ok)return reply(503);
 const jobs:Job[]=await q.json();if(!Array.isArray(jobs))return reply(503);
 const results=await Promise.all(jobs.map(async j=>{
  let provider:string|null=null,error:string|null=null;
  try{
   const paid=j.kind==="payment_verified",initial=j.kind==="invoice";
   const amount=new Intl.NumberFormat("en-NG",{style:"currency",currency:j.currency}).format(j.amount_minor/100);
   const subject=paid?"NIMENA — Test subscription payment verified":initial?"NIMENA — Test annual subscription invoice":"NIMENA — Test annual subscription reminder";
   const intro=paid?"Your sandbox annual subscription payment has been verified. Download your evaluation receipt in the portal.":initial?"Your annual subscription evaluation invoice is available.":"Your annual subscription evaluation invoice remains outstanding. If you recently paid, check its current status before retrying.";
   const link="https://nimena-membership-portal-git-stag-f78517-marseldokubos-projects.vercel.app/account?workspace=revised&view=renewals";
   const text=intro+"\n\nMembership: "+j.membership_number+"\nSubscription period: "+j.period_start+" to "+j.period_end+"\nEvaluation amount: "+amount+"\nInvoice reference: "+j.invoice_id+"\n\nSign in to Member Services: "+link+"\n\nControlled evaluation only. No real money is collected. Do not provide real payment details. This is not proof of official financial standing.\n\nNIMENA Membership Secretariat";
   const r=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"nimena-v3-renewal/"+j.id},body:JSON.stringify({from,to:[j.email],subject,text,reply_to:"membership@nimena.org.ng"}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(8000)});
   if(r.ok){const d=await r.json();if(typeof d.id==="string"&&d.id)provider=d.id;else error="missing_provider_id";}else error="provider_http_"+r.status;
  }catch{error="provider_request_failed";}
  try{const f=await rpc("v3_finish_renewal_test_mail",{p_id:j.id,p_lease:j.lease,p_provider:provider,p_error:error});return f.ok&&await f.json()===true;}catch{return false;}
 }));
 return reply(results.every(Boolean)?204:503);
 }catch{return reply(503);}
}
