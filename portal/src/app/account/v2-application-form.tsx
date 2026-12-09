import {v2Action} from "./v2-actions";
import {PersonalProfile,BackgroundEditor} from "./background-editor";
import {QualificationEditor} from "./qualification-editor";
import {ExperienceEditor} from "./experience-editor";
import {backgroundSchemas,profileFields} from "@/lib/application-background";
import type {BackgroundKey,RecordFields} from "@/lib/application-background";
import type {Qualification} from "./qualification-editor";
import type {Experience} from "./experience-editor";
export type DraftCase={id:string;reference:string;grade:string;route:string;stage:string;version:number;snapshot?:Record<string,unknown>};
export function applicationSteps(route:string){return ["personal","qualifications","experience","memberships","registrations",...(["GM2","CM3"].includes(route)?["maritime","sea"]:[]),"contributions","documents","review"];}
const labels:Record<string,string>={personal:"Personal details",qualifications:"Academic qualifications",experience:"Professional experience",memberships:"Professional memberships",registrations:"Engineering registrations",maritime:"Maritime credentials",sea:"Sea-service records",contributions:"Publications and contributions",documents:"Supporting documents",review:"Review and submission"};
export function draftHref(id:string,section:string){return "/account?workspace=v2&case="+encodeURIComponent(id)+"&section="+encodeURIComponent(section);}
export function V2ApplicationForm({c,section,email}:{c:DraftCase;section?:string;email:string}){
 const s=c.snapshot||{},steps=applicationSteps(c.route),done=Array.isArray(s.completed_sections)?s.completed_sections:[];
 const active=steps.includes(section||"")?section!:steps.find(k=>!done.includes(k))||"review";
 const index=steps.indexOf(active),complete=steps.filter(k=>done.includes(k)).length+1;
 const rows=<T,>(key:string):T[]=>Array.isArray(s[key])?s[key] as T[]:[];
 const profile=(s.personal_profile&&typeof s.personal_profile==="object"?s.personal_profile:{}) as RecordFields;
 return <div className="nw-v2-application" id={"case-"+c.id}>
 <section className="nw-card"><h2>Membership application</h2><p>{c.reference} · {c.grade} · {c.route}</p><div className="nw-progress"><progress value={complete} max={steps.length+1}/><strong>{Math.round(100*complete/(steps.length+1))}%</strong></div>
 <nav className="nw-check"><a href="/account?workspace=v2#new">Membership grade and route — selected</a>{steps.map(k=><a key={k} href={draftHref(c.id,k)} aria-current={k===active?"step":undefined}><span className={done.includes(k)?"nw-done":"nw-pending"}>{done.includes(k)?"✓":""}</span><strong>{labels[k]}</strong></a>)}</nav></section>
 <section className="nw-card"><h2>{labels[active]}</h2>
 {active==="documents"?<><p>Case-specific document uploads are not enabled yet. No legacy documents will be overwritten.</p><div className="nw-save"><a href={draftHref(c.id,steps[index-1])}>Back</a><a className="nw-primary" href={draftHref(c.id,"review")}>Continue</a></div></>:active==="review"?<>
 <dl className="nw-review-summary"><dt>Membership grade</dt><dd>{c.grade}</dd><dt>Admission route</dt><dd>{c.route}</dd>{Object.entries(profileFields).map(([k,label])=><div className="nw-review-pair" key={k}><dt>{label}</dt><dd>{profile[k]||"Not entered"}</dd></div>)}<dt>Telephone</dt><dd>{String(s.telephone||"")}</dd><dt>Email</dt><dd>{email}</dd></dl>
 {steps.filter(k=>!["personal","documents","review"].includes(k)).map(k=><section key={k}><h3>{labels[k]}</h3>{k==="contributions"?<p>{String(s.contributions||"None declared")}</p>:<>{rows<Record<string,unknown>>(k==="qualifications"?"qualification_records":k==="experience"?"experience_records":backgroundSchemas[k as BackgroundKey].column).map((r,i)=><dl key={i} className="nw-review-summary">{Object.entries(r).map(([key,val])=><div className="nw-review-pair" key={key}><dt>{key.replaceAll("_"," ")}</dt><dd>{String(val)}</dd></div>)}</dl>)}</>}</section>)}
 <p>Supporting documents and passport photograph must be connected before this form can be submitted.</p><div className="nw-save"><a href={draftHref(c.id,"documents")}>Back</a><button disabled className="nw-primary">Submit application</button></div></>:<form action={v2Action} key={active}>
 <input type="hidden" name="operation" value="save"/><input type="hidden" name="case_id" value={c.id}/><input type="hidden" name="version" value={c.version}/><input type="hidden" name="section" value={active}/>
 {active==="personal"?<PersonalProfile initial={profile} telephone={String(s.telephone||"")} email={email} legacy={String(s.full_name||"")}/>:active==="qualifications"?<QualificationEditor initial={rows<Qualification>("qualification_records")} legacy=""/>:active==="experience"?<ExperienceEditor initial={rows<Experience>("experience_records")} legacy=""/>:active==="contributions"?<label className="nw-outlined-field"><span className="nw-field-caption">Publications and institutional contributions</span><textarea name="contributions" rows={5} maxLength={8000} defaultValue={String(s.contributions||"")}/></label>:<BackgroundEditor section={active as BackgroundKey} initial={rows<RecordFields>(backgroundSchemas[active as BackgroundKey].column)}/>}
 <div className="nw-save" style={{marginTop:28}}><a href={index>0?draftHref(c.id,steps[index-1]):"/account?workspace=v2#applications"}>Back</a><button className="nw-primary" type="submit">Continue →</button></div></form>}
 </section></div>;
}
