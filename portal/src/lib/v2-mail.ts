import {displayReference} from "@/lib/v2-display-reference";
import {authConfig} from "@/lib/account-session";

type MailJob={id:string;lease_token:string;email:string;reference:string;case_id:string;kind:string;to_stage:string};
const stages:Record<string,string>={submitted:"Submitted",screening:"Secretariat screening",committee_review:"Membership Committee review",committee_chair:"Membership Committee Chairman review",board_review:"Board of Fellows review",board_chair:"Board Chairman review",national_chair:"National Chairman review",council:"Council consideration",final_list:"Final-list approval",conditions:"Approval conditions",active:"Active test membership",awaiting_information:"Awaiting information",deferred:"Deferred",declined:"Declined",withdrawn:"Withdrawn"};
export async function deliverV2Mail(){
 const config=authConfig(),service=process.env.SUPABASE_SECRET_KEY,key=process.env.RESEND_API_KEY,from=process.env.NIMENA_EMAIL_FROM;
 if(process.env.NIMENA_V2_ENABLED!=="true"||!config||!service?.startsWith("sb_secret_")||!key||!from)return;
 async function rpc(name:string,body:Record<string,unknown>){
  return fetch(config!.url+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:service!,"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",signal:AbortSignal.timeout(8000)});
 }
 try{
 const claim=await rpc("v2_claim_mail",{});if(!claim.ok)return;
 const jobs:MailJob[]=await claim.json();if(!Array.isArray(jobs))return;
 await Promise.all(jobs.map(async j=>{
 let provider:string|null=null,error:string|null=null;
 try{
 const action=j.kind==="action_required",ack=j.kind==="application_submitted",sponsor=j.kind==="sponsor_request",sponsorUpdate=j.kind==="sponsor_status_changed";
 const stage=stages[j.to_stage]||"Application updated";
 const subject=sponsor?"NIMENA — Test sponsorship request":sponsorUpdate?"NIMENA — Test sponsorship update":action?"NIMENA — Test application requires attention":ack?"NIMENA — Test application received":"NIMENA — Test application: "+stage;
 const message=sponsor?"A test membership application requests your sponsorship. Sign in to your own account, complete MFA and review the assigned application before responding.":sponsorUpdate?"A sponsor has responded to your test application. Sign in to check sponsorship status.":action?"An application requires your attention. Sign in using your authorized institutional account.":ack?"Your test membership application has been received.":j.to_stage==="conditions"?"Your test application has reached the approval conditions stage. Sign in to check the admission payment and remaining requirements.":j.to_stage==="active"?"Your preview membership is active. Sign in to view your membership and annual subscriptions.":"Your test membership application status has changed to "+stage+". Sign in to view the latest record.";
 const link="https://nimena-membership-portal.vercel.app/account?workspace=v2&"+(sponsor?"view=sponsors&":"")+"case="+encodeURIComponent(j.case_id);
 const text=message+"\n\nReference: "+displayReference(j.reference)+"\nStatus: "+stage+"\n\nView application: "+link+"\n\nThis is a controlled test notification, not an official membership decision.\n\nMembership Secretariat\nNigerian Institution of Marine Engineers and Naval Architects";
 const esc=(v:string)=>v.replace(/[&<>"\']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;","\"":"&quot;","\'":"&#39;"} as Record<string,string>)[c]||c);
 const html=`<div style="background:#f1f4f7;padding:24px;font-family:Arial,sans-serif;color:#19334c"><div style="max-width:600px;margin:auto;background:#fff;border:1px solid #dce5eb"><div style="background:#102c4d;padding:24px;color:white;border-bottom:3px solid #b99b55"><strong style="font-size:24px">NIMENA</strong><div style="font-size:13px">Membership Secretariat</div></div><div style="padding:28px"><h2 style="font-size:22px;margin:0 0 16px">${esc(stage)}</h2><p style="line-height:1.6">${esc(message)}</p><div style="padding:16px;background:#f2f5f8"><strong>Application reference</strong><p>${esc(displayReference(j.reference))}</p><strong>Current stage</strong><p>${esc(stage)}</p></div><p style="margin:28px 0"><a href="${esc(link)}" style="background:#102c4d;color:#fff;padding:12px 20px;text-decoration:none;border-radius:4px">View application</a></p><p style="font-size:12px;color:#596b79">Controlled test notification — not an official membership decision.</p></div><div style="padding:16px 28px;border-top:1px solid #dce5eb;font-size:12px">Nigerian Institution of Marine Engineers and Naval Architects<br>Membership Secretariat</div></div></div>`;
 const r=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"nimena-v2/"+j.id},body:JSON.stringify({from,to:[j.email],subject,text,html,reply_to:"membership@nimena.org.ng"}),signal:AbortSignal.timeout(8000)});
 if(r.ok){const x=await r.json();if(typeof x.id==="string"&&x.id.length>0)provider=x.id;else error="missing_provider_id";}else error="provider_http_"+r.status;
 }catch{error="provider_request_failed";}
 try{await rpc("v2_finish_mail",{p_id:j.id,p_lease:j.lease_token,p_provider:provider,p_error:error});}catch{console.error("V2 mail result recording failed");}
 }));
 }catch{console.error("V2 mail queue unavailable");}
}

type RenewalJob={id:string;lease_token:string;email:string;reference:string;membership_number:string;period_start:string;period_end:string;due_date:string;amount_kobo:number};
export async function deliverV2RenewalMail(){
 const config=authConfig(),service=process.env.SUPABASE_SECRET_KEY,key=process.env.RESEND_API_KEY,from=process.env.NIMENA_EMAIL_FROM;
 if(process.env.NIMENA_V2_ENABLED!=="true"||!config||!service?.startsWith("sb_secret_")||!key||!from)return;
 async function rpc(name:string,body:Record<string,unknown>){return fetch(config!.url+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:service!,"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",signal:AbortSignal.timeout(8000)});}
 try{
 const claim=await rpc("v2_claim_subscription_test_reminders",{});if(!claim.ok)return;
 const jobs:RenewalJob[]=await claim.json();if(!Array.isArray(jobs))return;
 await Promise.all(jobs.map(async j=>{
 let provider:string|null=null,error:string|null=null;
 try{
 const amount=new Intl.NumberFormat("en-NG",{style:"currency",currency:"NGN",maximumFractionDigits:2}).format(j.amount_kobo/100);
 const text="Your controlled NIMENA test membership has a sandbox subscription invoice.\n\nMembership: "+j.membership_number+"\nPeriod: "+j.period_start+" to "+j.period_end+"\nProvisional amount: "+amount+"\nDue date: "+j.due_date+"\nReference: "+j.reference+"\n\nView current status: https://nimena-membership-portal.vercel.app/account?workspace=v2&view=subscriptions\n\nThis is a test notification only. Do not use real payment details or send real money. If you have already completed the test payment, check its current status in the portal.";
 const sent=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"nimena-renewal-test/"+j.id},body:JSON.stringify({from,to:[j.email],subject:"NIMENA — Test annual subscription reminder",text,reply_to:"membership@nimena.org.ng"}),signal:AbortSignal.timeout(8000)});
 if(sent.ok){const data=await sent.json();if(typeof data.id==="string"&&data.id)provider=data.id;else error="missing_provider_id";}else error="provider_http_"+sent.status;
 }catch{error="provider_request_failed";}
 try{await rpc("v2_finish_subscription_test_reminder",{p_id:j.id,p_lease:j.lease_token,p_provider:provider,p_error:error});}catch{console.error("Renewal test reminder result unavailable");}
 }));
 }catch{console.error("Renewal test reminder queue unavailable");}
}
