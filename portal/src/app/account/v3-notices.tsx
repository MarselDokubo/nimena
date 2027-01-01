import {statusLabel} from "@/lib/v3-messages";
import {Icon} from "@/components/icon";
import {revisedRequest} from "@/lib/v3-isolated";
import {markNoticeRead} from "./v3-notice-actions";
import {PendingButton} from "@/components/pending-button";
const labels:Record<string,string>={application_received:"Application received",correction_requested:"Application corrections requested",sponsor_request:"Professional endorsement requested",sponsor_endorsed:"Professional endorsement recorded",sponsor_declined:"Professional sponsorship declined",sponsor_withdrawn:"Professional endorsement withdrawn",sponsor_clarification_required:"Sponsor clarification requested",benefactor_confirmed:"Financial support confirmed (not paid)",benefactor_declined:"Financial support declined",benefactor_revoked:"Financial support request revoked",office_assigned:"Institutional assignment recorded",office_action_required:"Assigned application requires attention",payment_verified:"Sandbox payment verified",payment_reversed:"Sandbox payment reversed",certificate_review_requested:"Certificate draft requires review"};
type Notice={id:string;case_id:string;case_revision:number;kind:string;created_at:string;read_at?:string;email_state:string};
const root="/account?workspace=revised";
function destination(n:Notice,role:string,assigned:Record<string,string>){
 const id=encodeURIComponent(n.case_id);
 if(role==="admin"||role==="auditor")return root+"&view=admin&section=applications&case="+id;
 if(role==="officer"&&n.kind==="certificate_review_requested")return root+"&view=certificates&office=national_chair&case="+id;
 if(role==="officer"||(role==="reviewer"&&n.kind.startsWith("office_"))){const o=assigned[n.case_id];return root+"&view=institutional"+(o?"&case="+id+"&office="+encodeURIComponent(o):"");}
 if(role==="sponsor"||role==="nominator"&&n.kind.startsWith("honorary_endorsement"))return root+"&view="+(n.kind.startsWith("honorary_")?"honorary-endorsements":"sponsors")+"&case="+id;
 if(role==="benefactor")return root;
 return root+"&case="+id;
}
export async function V3Notices({role,filter}:{role:string;filter?:string}){
 const selected=filter==="unread"||filter==="read"?filter:"all";
 const [rows,summary,queue]=await Promise.all([revisedRequest("notice_list"),revisedRequest("notice_summary"),["officer","reviewer"].includes(role)?revisedRequest("institutional_queue"):Promise.resolve(null)]);
 const assigned:Record<string,string>={};if(Array.isArray(queue))for(const r of queue)if(typeof r.case_id==="string"&&typeof r.office==="string")assigned[r.case_id]=r.office;
 const list:Notice[]=Array.isArray(rows)?rows:[],unread=Number(summary?.unread)||0,filtered=list.filter(n=>selected==="all"||(selected==="unread"?!n.read_at:!!n.read_at));
 return <section className="nw-card"><div className="nw-panel-heading"><div><h2>Notifications</h2><p>{unread} unread</p></div>{unread>0&&<form action={markNoticeRead}><input type="hidden" name="id" value="all"/><input type="hidden" name="filter" value={selected}/><PendingButton className="nw-secondary" pendingLabel="Updating…">Mark all as read</PendingButton></form>}</div><nav className="nw-notice-actions" aria-label="Notification filters">{["all","unread","read"].map(f=><a key={f} aria-current={f===selected?"page":undefined} className={f===selected?"nw-primary":"nw-secondary"} href={root+"&view=notices&section="+f}>{f==="all"?"All":f==="unread"?"Unread":"Read"}</a>)}</nav>{!Array.isArray(rows)?<p>We could not load your notifications. Please refresh the page.</p>:!filtered.length?<div className="nw-empty-notices"><Icon name="bell"/><h3>{selected==="unread"||selected==="all"?"You're all caught up":"No read notifications"}</h3><p>New activity will appear here.</p></div>:<div className="nw-notice-list">{filtered.map(n=><article className={"nw-qualification"+(!n.read_at?" nw-notice-unread":"")} key={n.id}><h3>{labels[n.kind]||(n.kind.startsWith("stage_")?"Application stage: "+n.kind.slice(6).replaceAll("_"," "):n.kind.replaceAll("_"," "))}{!n.read_at&&<span className="nw-status-pill">Unread</span>}</h3><p>Revision {n.case_revision} · {new Date(n.created_at).toLocaleString("en-GB",{timeZone:"Africa/Lagos"})} WAT</p><p>Email: {statusLabel(n.email_state)}</p><div className="nw-notice-actions"><a className="nw-primary" href={destination(n,role,assigned)}>Open related record</a>{!n.read_at&&<form action={markNoticeRead}><input type="hidden" name="id" value={n.id}/><input type="hidden" name="filter" value={selected}/><PendingButton className="nw-secondary" pendingLabel="Updating…">Mark as read</PendingButton></form>}</div></article>)}</div>}</section>;
}
