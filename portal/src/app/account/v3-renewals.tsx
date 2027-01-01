import {V3MemberRenewalPolicy,V3FinanceRenewalPolicy} from "./v3-renewal-policy";
import {cookies} from "next/headers";
import {redirect} from "next/navigation";
import {authConfig,sessionCookie} from "@/lib/account-session";
import {revisedEnabled} from "@/lib/v3-isolated";
import {PendingButton} from "@/components/pending-button";

type Invoice={id:string;membership_number:string;grade:string;period_start:string;period_end:string;amount_minor:number;currency:string;state:string;reference?:string;paid_at?:string;reminder?:number;mail?:{kind:string;state:string;attempts:number}[]};
async function renewalRequest(op:string,invoice?:string,reference?:string){
 if(!revisedEnabled())return null;
 const c=authConfig(),token=(await cookies()).get(sessionCookie)?.value;
 if(!c||!token)return null;
 try{const r=await fetch(c.url+"/rest/v1/rpc/v3_renewal_test_workspace",{method:"POST",headers:{apikey:c.key,Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify({p_op:op,p_invoice:invoice||null,p_reference:reference||null}),cache:"no-store",signal:AbortSignal.timeout(8000)});return r.ok?await r.json():null;}catch{return null;}
}
const back="/account?workspace=revised&view=renewals";
async function renewalAction(form:FormData){
 "use server";
 if(!revisedEnabled())redirect("/");
 const op=String(form.get("op")||""),invoice=String(form.get("invoice")||""),reference=String(form.get("reference")||"");
 if(op==="generate_next"){const r=await renewalRequest(op);redirect(back+"&result="+(r?"generated":"unavailable"));}
 const token=(await cookies()).get(sessionCookie)?.value;
 if(!token||!["reserve","verify"].includes(op)||!/^[a-f0-9-]{36}$/i.test(invoice))redirect(back+"&result=unavailable");
 let data:Record<string,unknown>|null=null;
 try{const r=await fetch("https://nimena-membership-portal.vercel.app/api/v3/renewal-test",{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify({op,invoice,reference}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(30000)});data=await r.json();}catch{}
 if(typeof data?.checkout_url==="string"&&/^https:\/\/checkout\.paystack\.com\/[A-Za-z0-9_-]+$/.test(data.checkout_url))redirect(data.checkout_url);
 const state=typeof data?.state==="string"&&["verified","pending","reversed","failed","abandoned","init_unknown"].includes(data.state)?data.state:"unavailable";
 redirect(back+"&result="+state);
}
const money=(n:number,c:string)=>new Intl.NumberFormat("en-NG",{style:"currency",currency:c}).format(n/100);
const mailLabels:Record<string,string>={queued:"Queued",sending:"Sending",provider_accepted:"Accepted by email provider",failed:"Retry scheduled",delivery_unknown:"Delivery uncertain — review required",cancelled:"Cancelled"};
const labels:Record<string,string>={outstanding:"Outstanding",verified:"Verified sandbox payment",ready:"Checkout available",initializing:"Checkout being prepared",init_unknown:"Checkout status uncertain",failed:"Payment failed",abandoned:"Payment abandoned",reversed:"Reversed — Finance review required"};
export async function V3Renewals({finance=false,result}:{finance?:boolean;result?:string}){
 const data=await renewalRequest(finance?"finance_list":"list");
 if(!data)return <section className="nw-card"><h2>Subscription access unavailable</h2><p>Finance access requires a current appointment and multi-factor authentication.</p></section>;
 const invoices:Invoice[]=Array.isArray(data.invoices)?data.invoices:[];
 const messages:Record<string,string>={generated:"Next-cycle evaluation invoice checked. Existing invoices are not duplicated.",verified:"Sandbox payment verified.",pending:"Payment confirmation pending.",unavailable:"Action unavailable. Please check your access or contact Finance.",reversed:"Reversed payment requires Finance review.",failed:"Payment failed.",abandoned:"Payment abandoned.",init_unknown:"Checkout response uncertain. Check payment status before retrying."};
 return <>{finance?<V3FinanceRenewalPolicy result={result}/>:<V3MemberRenewalPolicy result={result}/>}<section className="nw-card"><h2>{finance?"Annual subscription reconciliation":"Annual subscriptions"}</h2><p>Evaluation only — no real funds or official financial standing. Subscription years run from 1 July to 30 June. Admission-year charges are handled separately.</p>{result&&messages[result]&&<p role="status">{messages[result]}</p>}
 {finance?<p>Showing up to 500 most recent invoices. Verified: {invoices.filter(i=>i.state==="verified").length} · Outstanding or unresolved: {invoices.filter(i=>i.state!=="verified").length}</p>:data.registered?<form action={renewalAction}><input type="hidden" name="op" value="generate_next"/><PendingButton className="nw-secondary" pendingLabel="Checking…">Generate next-year evaluation invoice</PendingButton></form>:<p>Your renewal invoices become available after evaluation membership activation.</p>}
 {!invoices.length&&<p>No annual renewal invoices have been generated.</p>}
 {invoices.map(i=><article className="nw-qualification" key={i.id}><h3>{i.period_start} to {i.period_end}</h3><p>{i.membership_number} · {i.grade} · {i.currency} {money(i.amount_minor,i.currency)}</p><p><strong>{labels[i.state]||i.state}</strong>{i.reminder!=null&&i.state!=="verified"?" · Reminder milestone: day "+i.reminder:""}</p>{i.currency==="USD"&&<p>USD checkout uses the sandbox merchant capability; if unsupported, contact Finance. No currency conversion is applied.</p>}{i.reference&&<p>Reference: {i.reference}</p>}
 {finance&&i.mail&&i.mail.length>0&&<div><h4>Notification history</h4>{i.mail.map(m=><p key={m.kind}>{m.kind.replaceAll("_"," ")} · {mailLabels[m.state]||m.state} · {m.attempts} attempt(s)</p>)}</div>}
 {i.state==="verified"&&i.reference&&<a href={"/api/v3/renewal-receipt?reference="+encodeURIComponent(i.reference)}>Download sandbox receipt (PDF)</a>}
 {!finance&&["outstanding","ready","failed","abandoned"].includes(i.state)&&<form action={renewalAction}><input type="hidden" name="op" value="reserve"/><input type="hidden" name="invoice" value={i.id}/><PendingButton className="nw-primary" pendingLabel="Opening Paystack…">Pay annual subscription (test)</PendingButton></form>}
 {!finance&&i.reference&&<form action={renewalAction}><input type="hidden" name="op" value="verify"/><input type="hidden" name="invoice" value={i.id}/><input type="hidden" name="reference" value={i.reference}/><PendingButton className="nw-secondary" pendingLabel="Checking…">Check transaction status</PendingButton></form>}</article>)}</section></>;
}
