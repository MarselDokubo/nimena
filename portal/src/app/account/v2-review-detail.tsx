import {workflowRequest} from "@/lib/application-workflow";
import {categories} from "@/lib/draft-evidence";
import {profileFields,backgroundSchemas} from "@/lib/application-background";
import {PrintApplication} from "./passport-panel";
import {v2Action} from "./v2-actions";
type Evidence={id:string;category:string;name:string|null;scan_state:string;verified_at:string|null};
type History={id:number;office:string;action:string;stage:string;note:string;created_at:string};
type Detail={id:string;reference:string;grade:string;route:string;stage:string;version:number;submitted_at:string;declaration:string;email:string;snapshot:Record<string,unknown>;evidence:Evidence[];history:History[]};
const format=(s:string)=>s.replaceAll("_"," ").replace(/^./,x=>x.toUpperCase());
const date=(s:string)=>new Date(s).toLocaleString("en-GB",{timeZone:"Africa/Lagos",dateStyle:"medium",timeStyle:"short"});
const actionLabels:Record<string,string>={start_screening:"Start screening",route:"Forward for review",request_information:"Request additional information",recommend:"Record recommendation",approve:"Approve",return_review:"Return for review"};
const recordLabels:Record<string,string>={institution:"Institution",qualification:"Qualification",discipline:"Course or discipline",award_year:"Year awarded",status:"Status",employer:"Employer",position:"Position",practice_type:"Practice type",start_date:"Start date",end_date:"End date",responsibilities:"Responsibilities",projects:"Projects",current:"Current employment"};
function value(v:unknown){return v===true?"Yes":v===false?"No":typeof v==="string"?v==="in_progress"?"In progress":v==="awarded"?"Awarded":v:typeof v==="number"?String(v):"";}
function Details({data,labels}:{data:Record<string,unknown>;labels?:Record<string,string>}){
 return <dl className="nw-fields" style={{margin:"16px 0",rowGap:16}}>{Object.entries(data).filter(([k,v])=>k!=="catalog_review_fields"&&value(v)!=="").map(([k,v])=><div key={k} style={{minWidth:0}}><dt style={{fontFamily:"Georgia,serif",color:"#526575",marginBottom:6}}>{labels?.[k]||recordLabels[k]||format(k)}</dt><dd style={{margin:0,whiteSpace:"pre-wrap",overflowWrap:"anywhere"}}>{value(v)}</dd></div>)}</dl>;
}
function Records({title,rows}:{title:string;rows:unknown}){
 const list=Array.isArray(rows)?rows.filter(r=>r&&typeof r==="object"&&!Array.isArray(r)) as Record<string,unknown>[]:[];
 return <section className="nw-card" style={{marginTop:16}}><h2>{title}</h2>{list.length===0?<p>None declared.</p>:list.map((r,i)=><div key={i} className="nw-qualification"><h3>{title} {i+1}</h3><Details data={r}/>{Array.isArray(r.catalog_review_fields)&&r.catalog_review_fields.length>0&&<p>Unlisted catalogue entries require review: {r.catalog_review_fields.map(String).join(", ")}</p>}</div>)}</section>;
}
export async function V2ReviewDetail({id,version,office,back,actions}:{id:string;version:number;office:string;back:string;actions:string[]}){
 const res=await workflowRequest("rpc/v2_review_detail",{p_case:id,p_version:version,p_office:office});
 let d:Detail|null=null;if(res?.ok){try{const x=await res.json();if(x?.id===id&&x.version===version&&x.snapshot&&Array.isArray(x.evidence)&&Array.isArray(x.history))d=x;}catch{}}
 if(!d)return <section className="nw-card"><a href={back}>← Assigned applications</a><h2>Application unavailable</h2><p>Current assignment and verified MFA are required.</p></section>;
 const s=d.snapshot,profile=s.personal_profile&&typeof s.personal_profile==="object"?s.personal_profile as Record<string,unknown>:{};
 const fileUrl=(e:Evidence,preview=false)=>"/api/internal/v2-evidence?"+new URLSearchParams({case:id,version:String(version),office,evidence:e.id,...(preview?{preview:"1"}:{})}).toString();
 const portrait=d.evidence.find(e=>e.category==="passport"&&e.scan_state!=="rejected");
 return <div className="nw-staff-review">
 <div className="nw-print-controls" style={{display:"flex",justifyContent:"space-between",alignItems:"center",gap:16,marginBottom:16}}><a href={back}>← Assigned applications</a><PrintApplication/></div>
 <section className="nw-card"><div style={{display:"flex",justifyContent:"space-between",alignItems:"flex-start",gap:16,flexWrap:"wrap"}}><div><h2>{String(s.full_name||"Membership applicant")}</h2><p style={{overflowWrap:"anywhere"}}>{d.reference}</p><p>{format(d.grade)} · {d.route} · Version {d.version}</p></div><span className="nw-badge">{format(d.stage)}</span></div><p>Submitted {date(d.submitted_at)} WAT</p><h3>Personal details</h3>{portrait&&<img src={fileUrl(portrait,true)} alt="Submitted passport photograph" className="nw-passport"/>}<Details data={{...profile,telephone:s.telephone,email:d.email}} labels={{...profileFields,telephone:"Telephone",email:"Account email"}}/></section>
 <Records title="Academic qualifications" rows={s.qualification_records}/><Records title="Professional experience" rows={s.experience_records}/>
 <Records title="Professional memberships" rows={s[backgroundSchemas.memberships.column]}/><Records title="Engineering registrations" rows={s[backgroundSchemas.registrations.column]}/>
 {["GM2","CM3"].includes(d.route)&&<><Records title="Maritime credentials" rows={s[backgroundSchemas.maritime.column]}/><Records title="Sea-service records" rows={s[backgroundSchemas.sea.column]}/></>}
 <section className="nw-card"><h2>Publications and institutional contributions</h2><p style={{whiteSpace:"pre-wrap"}}>{value(s.contributions)||"None declared."}</p></section>
 <section className="nw-card"><h2>Supporting documents ({d.evidence.length})</h2><p>Controlled test files only. Pending files have not passed malware or authenticity checks. Download only if expected; do not open unexpected documents.</p>{d.evidence.map(e=><div className="nw-evidence-row" key={e.id}><div style={{minWidth:0,overflowWrap:"anywhere"}}><strong>{e.category==="passport"?"Passport photograph":categories[e.category]||format(e.category)}</strong><p>{e.name?.slice(37)||"Document"} · {e.scan_state==="pending"?"Pending verification":format(e.scan_state)}{e.verified_at?" · Verified "+date(e.verified_at):""}</p></div>{e.scan_state!=="rejected"&&e.name&&<a className="nw-secondary" href={fileUrl(e)}>Download</a>}</div>)}</section>
 <section className="nw-card"><h2>Applicant declaration</h2><p>{d.declaration}</p><p>Recorded at submission · Version {d.version}</p></section>
 <section className="nw-card"><h2>Application history</h2>{d.history.map(e=><div key={e.id} style={{borderBottom:"1px solid #dce5eb",padding:"12px 0"}}><strong>{format(e.action)}</strong><p>{format(e.office)} · {date(e.created_at)} WAT</p><p style={{whiteSpace:"pre-wrap"}}>{e.note}</p></div>)}</section>
 {actions.length>0&&<section className="nw-card nw-print-controls"><h2>Review decision</h2><form action={v2Action}><input type="hidden" name="operation" value="decision"/><input type="hidden" name="case_id" value={id}/><input type="hidden" name="version" value={version}/><input type="hidden" name="office" value={office}/><input type="hidden" name="return_detail" value="1"/><div className="nw-fields" style={{rowGap:24}}><label className="nw-outlined-field"><span className="nw-field-caption">Decision</span><select name="decision" required defaultValue=""><option value="">Select decision</option>{actions.map(a=><option key={a} value={a}>{actionLabels[a]||format(a)}</option>)}</select></label><label className="nw-outlined-field"><span className="nw-field-caption">Reasons</span><textarea name="note" required minLength={3} maxLength={2000} rows={4}/></label></div><label style={{display:"flex",alignItems:"center",gap:10,margin:"24px 0"}}><input style={{width:18,height:18,margin:0,flexShrink:0}} type="checkbox" name="conflict_free" required/>I declare no conflict of interest.</label><button className="nw-primary">Record decision</button></form></section>}
 </div>;
}
