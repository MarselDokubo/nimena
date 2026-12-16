"use client";
import {useState} from "react";
import {useFormStatus} from "react-dom";
import {PendingButton} from "@/components/pending-button";
import {revisedAction} from "./v3-actions";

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
 {selected&&<article className="nw-qualification"><h3>{selected.label}</h3><p>{selected.safeguards}</p>{pathway&&<><h3>{pathway.route_code} — {pathway.label}</h3><p>{pathway.interpretation}</p><p><strong>Supporting evidence:</strong> {pathway.evidence_scope}</p></>}<small>{selected.form_code} · Version {selected.form_version} · {selected.review_body==="board"?"Board of Fellows":"Membership Committee"}</small></article>}
 <PendingButton className="nw-primary" disabled={!selected||!pathway} pendingLabel="Opening application…">{nomination?"Continue to nomination":"Continue to application"}</PendingButton>
 </form></section>;
}

type WizardProps={id:string;revision:number;grade:string;label:string;fields:Field[];payload:Record<string,string>};
const steps=["Personal details","Route-specific information","Review and declaration"];
export function V3IntakeWizard({id,revision,grade,label,fields,payload}:WizardProps){
 const [step,setStep]=useState(0),[values,setValues]=useState<Record<string,string>>(()=>({...payload}));
 const [declared,setDeclared]=useState(payload.declaration==="accepted");
 const nameLabel=grade==="honorary"?"Nominator name":"Applicant name";
 const allFields=[{field_key:"name",label:nameLabel,required:true},{field_key:"contact",label:"Contact reference",required:true},...fields];
 const set=(k:string,v:string)=>setValues(old=>({...old,[k]:v}));
 const missing=allFields.filter(f=>f.required&&!values[f.field_key]?.trim());
 const complete=allFields.filter(f=>f.required&&values[f.field_key]?.trim()).length;
 const required=allFields.filter(f=>f.required).length;
 return <form action={revisedAction} className="nw-v3-intake">
 <input type="hidden" name="case_id" value={id}/><input type="hidden" name="revision" value={revision}/>
 {allFields.map(f=><input key={f.field_key} type="hidden" name={"field_"+f.field_key} value={values[f.field_key]||""}/>)}
 {declared&&<input type="hidden" name="field_declaration" value="accepted"/>}
 <p>Step {step+1} of {steps.length} · {complete} of {required} required fields entered</p>
 <progress className="nw-v3-progress" aria-label="Required intake fields completed" value={complete} max={Math.max(1,required)}/>
 <IntakeSteps step={step} setStep={setStep}/>
 <h3>{steps[step]}</h3>
 {step===0&&<div className="nw-fields"><label className="nw-outlined-field"><span className="nw-field-caption">{nameLabel} *</span><input value={values.name||""} onChange={e=>set("name",e.target.value)}/></label><label className="nw-outlined-field"><span className="nw-field-caption">Contact reference *</span><input value={values.contact||""} onChange={e=>set("contact",e.target.value)}/></label></div>}
 {step===1&&<div className="nw-fields">{fields.map(f=><label className="nw-outlined-field" key={f.field_key}><span className="nw-field-caption">{f.label}{f.required?" *":""}</span><textarea maxLength={8000} value={values[f.field_key]||""} onChange={e=>set(f.field_key,e.target.value)}/></label>)}</div>}
 {step===2&&<><dl className="nw-review-summary">{allFields.map(f=><div className="nw-review-pair" key={f.field_key}><dt>{f.label}</dt><dd>{values[f.field_key]?.trim()||"Not provided"}</dd></div>)}</dl>{missing.length>0&&<p role="status">Complete the required information: {missing.map(f=>f.label).join(", ")}.</p>}<label><input type="checkbox" checked={declared} onChange={e=>setDeclared(e.target.checked)}/> I affirm the information for this {label} is complete and accurate for the fictional test. Evidence references do not establish authenticity.</label><p>Validation locks the test intake. Supporting evidence and independent verification remain separate. This is not a membership decision.</p></>}
 <IntakeControls step={step} setStep={setStep} canLock={missing.length===0&&declared}/>
 <small>Save draft before leaving this page. Switching between these steps retains your entries; saving returns to the first step with the stored values.</small>
 </form>;
}

function IntakeSteps({step,setStep}:{step:number;setStep:(n:number)=>void}){
 const {pending}=useFormStatus();
 return <nav className="nw-v3-steps" aria-label="Application intake steps">{steps.map((s,i)=><button type="button" key={s} disabled={pending} aria-current={step===i?"step":undefined} onClick={()=>setStep(i)}>{i+1}. {s}</button>)}</nav>;
}
function IntakeControls({step,setStep,canLock}:{step:number;setStep:(n:number)=>void;canLock:boolean}){
 const {pending}=useFormStatus();
 return <div className="nw-v3-intake-controls"><PendingButton className="nw-secondary" name="op" value="save" pendingLabel="Saving draft…">Save draft</PendingButton><div>{step>0&&<button type="button" disabled={pending} className="nw-secondary" onClick={()=>setStep(step-1)}>Back</button>}{step<steps.length-1?<button type="button" disabled={pending} className="nw-primary" onClick={()=>setStep(step+1)}>Continue</button>:<PendingButton className="nw-primary" name="op" value="ready" disabled={!canLock} pendingLabel="Validating application…">Validate and lock test intake</PendingButton>}</div></div>;
}
