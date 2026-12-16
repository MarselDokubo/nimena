"use client";
import {useState} from "react";
import {useFormStatus} from "react-dom";
import {PendingButton} from "@/components/pending-button";
import {revisedAction} from "./v3-actions";
import {identityFields,fundingLabels,certificateName} from "./v3-identity";

type Form={grade:string;form_code:string;form_version:number;label:string;safeguards:string;review_body:string};
type Route={grade:string;route_code:string;label:string;interpretation:string;evidence_scope:string};
type Field={field_key:string;label:string;required:boolean};
const order=["student","graduate","associate","corporate","fellow","honorary"];
const labels:Record<string,string>={student:"Student Member",graduate:"Graduate Member",associate:"Associate Member",corporate:"Corporate Member",fellow:"Fellow",honorary:"Honorary Fellow nomination"};

export function V3ApplicationSelector({forms,routes,nomination}:{forms:Form[];routes:Route[];nomination:boolean}){
 const [grade,setGrade]=useState(""),[routeCode,setRouteCode]=useState("");
 const selected=forms.find(f=>f.grade===grade);
 const applicable=routes.filter(r=>r.grade===grade);
 const pathway=applicable.find(r=>r.route_code===routeCode);
 return <section className="nw-card"><h2>Membership grade and route</h2><p>Select the membership grade and applicable admission pathway to open the corresponding application.</p>
 <form action={revisedAction}><input type="hidden" name="op" value="create"/>
 <div className="nw-fields">
 <label className="nw-outlined-field"><span className="nw-field-caption">Membership grade</span><select name="grade" required value={grade} onChange={e=>{setGrade(e.target.value);setRouteCode("");}}><option value="">Select membership grade</option>{[...forms].sort((a,b)=>order.indexOf(a.grade)-order.indexOf(b.grade)).map(f=><option key={f.grade} value={f.grade}>{labels[f.grade]||f.label}</option>)}</select></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Principal admission pathway</span><select name="route" required disabled={!selected} value={routeCode} onChange={e=>setRouteCode(e.target.value)}><option value="">{selected?"Select applicable pathway":"Select membership grade first"}</option>{applicable.map(r=><option key={r.route_code} value={r.route_code}>{r.route_code} — {r.label}</option>)}</select></label>
 </div>
 {selected&&<article className="nw-qualification"><h3>{selected.label}</h3><p>{selected.grade==="student"?"For students in an applicable recognised programme. Professional sponsorship is not required. Financial sponsorship is optional.":selected.grade==="graduate"||selected.grade==="associate"?"Professional two-sponsor endorsement is not mandatory for this grade. Financial sponsorship is optional.":selected.grade==="corporate"?"Two eligible professional sponsors must independently endorse the application. Financial sponsorship is optional and separate.":selected.grade==="fellow"?"Two eligible Fellow endorsements are normally required. Any exception requires express institutional authority. Financial sponsorship is optional.":selected.safeguards}</p>{pathway&&<><h3>{pathway.route_code} — {pathway.label}</h3><p>{pathway.interpretation}</p><p><strong>Supporting evidence:</strong> {pathway.evidence_scope}</p></>}<small>{selected.form_code} · Version {selected.form_version} · {selected.review_body==="board"?"Board of Fellows":"Membership Committee"}</small></article>}
 <PendingButton className="nw-primary" disabled={!selected||!pathway} pendingLabel="Opening application…">{nomination?"Continue to nomination":"Continue to application"}</PendingButton>
 </form></section>;
}

type WizardProps={id:string;revision:number;grade:string;label:string;fields:Field[];payload:Record<string,string>;email:string};
export function V3IntakeWizard({id,revision,grade,label,fields,payload,email}:WizardProps){
 const ordinary=grade!=="honorary";
 const steps=ordinary?["Personal details","Academic / route information","Financial sponsorship","Review and declaration"]:["Nominator details","Nomination information","Review and declaration"];
 const [step,setStep]=useState(0),[values,setValues]=useState<Record<string,string>>(()=>({...payload,name_order:payload.name_order||"first",funding_preference:payload.funding_preference||"self"}));
 const [declared,setDeclared]=useState(payload.declaration==="accepted");
 const [confirmed,setConfirmed]=useState(payload.name_confirmed==="yes");
 const personal=ordinary?identityFields:[{field_key:"name",label:"Nominator name",required:true},{field_key:"contact",label:"Nominator contact information",required:true}];
 const allFields=[...personal,...fields];
 const set=(k:string,v:string)=>{setValues(old=>({...old,[k]:v}));setDeclared(false);if(["first_name","surname","other_names","name_order"].includes(k))setConfirmed(false);};
 const missing=allFields.filter(f=>f.required&&!values[f.field_key]?.trim());
 const phoneValid=!ordinary||(/^[+0-9() .-]{7,30}$/.test(values.phone||"")&&(values.phone||"").replace(/[^0-9]/g,"").length>=7&&(values.phone||"").replace(/[^0-9]/g,"").length<=15);
 const complete=allFields.filter(f=>f.required&&values[f.field_key]?.trim()).length;
 const required=allFields.filter(f=>f.required).length;
 const full=certificateName(values);
 const control=(f:Field)=>{const k=f.field_key;return <label className="nw-outlined-field" key={k}><span className="nw-field-caption">{f.label}{f.required?" *":""}</span>{k==="title"?<select value={values[k]||""} onChange={e=>set(k,e.target.value)}><option value="">Select title (optional)</option>{["Mr.","Mrs.","Miss","Ms.","Dr.","Engr.","Prof.","Other"].map(x=><option key={x}>{x}</option>)}</select>:k==="sex"?<select value={values[k]||""} onChange={e=>set(k,e.target.value)}><option value="">Select (optional)</option>{["Male","Female","Prefer not to say"].map(x=><option key={x}>{x}</option>)}</select>:k==="address"?<textarea maxLength={500} value={values[k]||""} onChange={e=>set(k,e.target.value)}/>:<input type={k==="birth_date"?"date":k==="phone"?"tel":"text"} maxLength={k==="phone"?30:150} autoComplete="off" value={values[k]||""} onChange={e=>set(k,e.target.value)}/>}</label>};
 return <form action={revisedAction} className="nw-v3-intake">
 <input type="hidden" name="case_id" value={id}/><input type="hidden" name="revision" value={revision}/>
 {allFields.map(f=><input key={f.field_key} type="hidden" name={"field_"+f.field_key} value={values[f.field_key]||""}/>)}
 {ordinary&&<><input type="hidden" name="field_identity_schema" value="2"/><input type="hidden" name="field_name_order" value={values.name_order}/><input type="hidden" name="field_name_confirmed" value={confirmed?"yes":"no"}/><input type="hidden" name="field_funding_preference" value={values.funding_preference}/><input type="hidden" name="field_name" value={full||payload.name||""}/><input type="hidden" name="field_contact" value={values.phone||payload.contact||""}/></>}
 {declared&&<input type="hidden" name="field_declaration" value="accepted"/>}
 <p>Step {step+1} of {steps.length} · {complete} of {required} required fields entered</p>
 <progress className="nw-v3-progress" aria-label="Required intake fields completed" value={complete} max={Math.max(1,required)}/>
 <IntakeSteps steps={steps} step={step} setStep={setStep}/>
 <h3>{steps[step]}</h3>
 {step===0&&<>{ordinary?<><p>Enter names as shown on your identification. Use fictional details in this preview.</p>{payload.name&&!payload.first_name&&!payload.surname&&<p className="nw-notice">Previously entered name: {payload.name}. Please separate and confirm the names; no automatic name splitting is used.</p>}{payload.contact&&!payload.phone&&<p>Previously entered contact: {payload.contact}. Enter the telephone number separately.</p>}<div className="nw-fields">{personal.slice(0,8).map(control)}</div>
 <article className="nw-qualification"><h3>Name arrangement for certification</h3><label><input type="radio" checked={values.name_order==="first"} onChange={()=>set("name_order","first")}/> First name – Other names – Surname</label><label><input type="radio" checked={values.name_order==="surname"} onChange={()=>set("name_order","surname")}/> Surname – First name – Other names</label><div className="nw-v3-name-preview"><small>Certificate name preview</small><h2>{full||"Your full name"}</h2></div><label><input type="checkbox" checked={confirmed} disabled={!values.first_name?.trim()||!values.surname?.trim()} onChange={e=>{setConfirmed(e.target.checked);setDeclared(false);}}/> I confirm the spelling and arrangement of my names.</label></article>
 <h3>Contact information</h3><div className="nw-fields"><label className="nw-outlined-field"><span className="nw-field-caption">Registered account email</span><input type="email" readOnly value={email}/></label>{personal.slice(8).map(control)}</div>{!phoneValid&&values.phone&&<p role="status">Enter a telephone number with 7–15 digits, optionally including country code.</p>}</>:<div className="nw-fields">{personal.map(control)}</div>}</>}
 {step===1&&<div className="nw-fields">{fields.map(f=><label className="nw-outlined-field" key={f.field_key}><span className="nw-field-caption">{f.label}{f.required?" *":""}</span><textarea maxLength={8000} value={values[f.field_key]||""} onChange={e=>set(f.field_key,e.target.value)}/></label>)}</div>}
 {ordinary&&step===2&&<><p>Financial support is optional and is not a professional endorsement.</p>{Object.entries(fundingLabels).map(([k,v])=><label key={k}><input type="radio" checked={values.funding_preference===k} onChange={()=>set("funding_preference",k)}/> {v}</label>)}{values.funding_preference!=="self"&&<p>After validating this intake, open Financial sponsor / benefactor to request independent confirmation for the saved revision. No money is collected and confirmation does not establish payment.</p>}</>}
 {step===steps.length-1&&<><dl className="nw-review-summary">{allFields.map(f=><div className="nw-review-pair" key={f.field_key}><dt>{f.label}</dt><dd>{values[f.field_key]?.trim()||"Not provided"}</dd></div>)}{ordinary&&<><div className="nw-review-pair"><dt>Certificate name</dt><dd>{full||"Not provided"}</dd></div><div className="nw-review-pair"><dt>Registered email</dt><dd>{email}</dd></div><div className="nw-review-pair"><dt>Funding preference</dt><dd>{fundingLabels[values.funding_preference]}</dd></div></>}</dl>{missing.length>0&&<p role="status">Complete the required information: {missing.map(f=>f.label).join(", ")}.</p>}{ordinary&&!confirmed&&<p>Confirm your certificate name in Personal details.</p>}{!phoneValid&&<p>Check the telephone number.</p>}<label><input type="checkbox" checked={declared} onChange={e=>setDeclared(e.target.checked)}/> I affirm the information for this {label} is complete and accurate for the fictional test. Evidence references do not establish authenticity.</label><p>Validation locks the test intake. Supporting evidence and independent verification remain separate. This is not a membership decision.</p></>}
 <IntakeControls step={step} last={steps.length-1} setStep={setStep} canLock={missing.length===0&&declared&&phoneValid&&(!ordinary||confirmed)}/>
 <small>Save draft before leaving this page. Switching between steps retains entries; saving returns to the first step with the stored values.</small>
 </form>;
}
function IntakeSteps({steps,step,setStep}:{steps:string[];step:number;setStep:(n:number)=>void}){
 const {pending}=useFormStatus();
 return <nav className="nw-v3-steps" aria-label="Application intake steps">{steps.map((s,i)=><button type="button" key={s} disabled={pending} aria-current={step===i?"step":undefined} onClick={()=>setStep(i)}>{i+1}. {s}</button>)}</nav>;
}
function IntakeControls({step,last,setStep,canLock}:{step:number;last:number;setStep:(n:number)=>void;canLock:boolean}){
 const {pending}=useFormStatus();
 return <div className="nw-v3-intake-controls"><PendingButton className="nw-secondary" name="op" value="save" pendingLabel="Saving draft…">Save draft</PendingButton><div>{step>0&&<button type="button" disabled={pending} className="nw-secondary" onClick={()=>setStep(step-1)}>Back</button>}{step<last?<button type="button" disabled={pending} className="nw-primary" onClick={()=>setStep(step+1)}>Continue</button>:<PendingButton className="nw-primary" name="op" value="ready" disabled={!canLock} pendingLabel="Validating application…">Validate and lock test intake</PendingButton>}</div></div>;
}
