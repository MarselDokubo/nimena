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
 let claimed=false,provider:string|null=null;
 try{const claim=await rpc("v3_mail_claim",{p_id:id,p_allow:allow});if(!claim.ok)return;const item=await claim.json();if(!item||typeof item.payer_email!=="string"||!allow.includes(item.payer_email))return;
 claimed=true;
 const response=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"nimena-v3-benefactor-"+id},body:JSON.stringify({from,to:[item.payer_email],subject:"NIMENA development test — financial support request",text:"A fictional NIMENA test application requests limited financial support for "+item.purpose+". Maximum NGN "+(Number(item.limit_kobo)/100).toFixed(2)+". Sign in independently at "+origin+"/account?workspace=revised to confirm or decline. No real funds, membership decision or obligation are created."}),signal:AbortSignal.timeout(10000)});
 if(response.ok){const data=await response.json();if(typeof data.id==="string")provider=data.id;}
 }catch{/* No automatic retry for uncertain delivery. */}
 finally{if(claimed)try{await rpc("v3_mail_finish",{p_id:id,p_provider_id:provider});}catch{/* reconcile sending state */}}
}
