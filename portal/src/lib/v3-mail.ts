import "server-only";
import {authConfig} from "@/lib/account-session";
import {revisedEnabled} from "@/lib/v3-isolated";
export async function deliverInvitation(id:string){
 if(process.env.NIMENA_V3_SHARED_DB==="true"||!revisedEnabled()||process.env.NIMENA_V3_MAIL_ENABLED!=="true")return;
 const cfg=authConfig(),secret=process.env.NIMENA_V3_SERVICE_KEY,key=process.env.NIMENA_V3_RESEND_KEY,from=process.env.NIMENA_V3_MAIL_FROM,origin=process.env.NIMENA_V3_PREVIEW_ORIGIN;
 const allow=(process.env.NIMENA_V3_MAIL_ALLOWLIST||"").split(",").map(s=>s.trim().toLowerCase()).filter(Boolean);
 if(!cfg||!secret?.startsWith("sb_secret_")||!key||!from||!origin||!allow.length)return;
 try{const u=new URL(origin);if(u.protocol!=="https:"||u.origin!==origin||!u.hostname.endsWith(".vercel.app")||u.hostname==="nimena-membership-portal.vercel.app")return;}catch{return;}
 const rpc=async(op:string,body:Record<string,unknown>)=>fetch(cfg.url+"/rest/v1/rpc/"+op,{method:"POST",headers:{apikey:secret,"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",signal:AbortSignal.timeout(8000)});
 const escapeHtml=(v:string)=>v.replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"} as Record<string,string>)[c]);
 let claimed=false,provider:string|null=null;
 try{const claim=await rpc("v3_mail_claim",{p_id:id,p_allow:allow});if(!claim.ok)return;const item=await claim.json();if(!item||typeof item.payer_email!=="string"||!allow.includes(item.payer_email))return;
 claimed=true;
 const purpose=({application:"Application fee",admission:"Admission fee",subscription:"Annual subscription"} as Record<string,string>)[String(item.purpose)]||"Membership fee";
 const amount=new Intl.NumberFormat("en-NG",{style:"currency",currency:"NGN"}).format(Number(item.limit_kobo)/100);
 const url=origin+"/account?workspace=revised";
 const subject="NIMENA | Financial support confirmation (test)";
 const text="You have received a fictional NIMENA financial support request. Fee: "+purpose+". Maximum support: "+amount+". Sign in independently at "+url+" to review and confirm or decline. This is a controlled test; no actual payment or membership decision is created.";
 const html='<div style="font-family:Arial,sans-serif;max-width:600px;margin:auto;color:#18334f"><div style="background:#09264c;color:white;padding:24px"><strong style="font-size:24px">NIMENA</strong><p>Nigerian Institution of Marine Engineers and Naval Architects</p></div><div style="padding:24px;border:1px solid #dce3e8"><p style="color:#64748b">CONTROLLED DEVELOPMENT TEST</p><h2>Financial support request</h2><p>You have been nominated to provide limited financial support for a fictional membership application.</p><p><strong>Fee category:</strong> '+escapeHtml(purpose)+'<br><strong>Maximum support:</strong> '+escapeHtml(amount)+'</p><p>Sign in with your own authorised account to review the request, confirm or decline. Confirmation is not payment or professional endorsement.</p><p><a style="display:inline-block;background:#09264c;color:white;padding:12px 20px;text-decoration:none;border-radius:4px" href="'+escapeHtml(url)+'">Review support request</a></p><p>No real funds, obligation or official membership decision are created. If you were not expecting this test invitation, disregard it.</p></div><p style="font-size:12px;color:#64748b">NIMENA Member Services · Development preview</p></div>';
 const response=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"nimena-v3-benefactor-"+id},body:JSON.stringify({from,to:[item.payer_email],subject,text,html}),signal:AbortSignal.timeout(10000)});
 if(response.ok){const data=await response.json();if(typeof data.id==="string")provider=data.id;}
 }catch{/* No automatic retry for uncertain delivery. */}
 finally{if(claimed)try{await rpc("v3_mail_finish",{p_id:id,p_provider_id:provider});}catch{/* reconcile sending state */}}
}
