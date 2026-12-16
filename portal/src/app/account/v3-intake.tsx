"use client";
import {useState,useRef,useEffect,useCallback} from "react";
import {V3StructuredEditors} from "./v3-structured-editors";
import {applicableRecords,validateStructuredRecords,type RecordKey} from "@/lib/v3-structured-records";
import {useFormStatus} from "react-dom";
import {PendingButton} from "@/components/pending-button";
import {revisedAction,saveV3Draft} from "./v3-actions";
import {RouteControl,StudyYear,BenefactorFields,friendlyLabel} from "./v3-controls";
import {V3ApplicationDocument} from "./v3-document";
import {V3EvidencePicker} from "./v3-evidence-picker";
import type {V3File,V3Photo} from "./v3-evidence-types";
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

type WizardProps={id:string;revision:number;grade:string;route:string;label:string;fields:Field[];payload:Record<string,string>;email:string;initialFiles:V3File[]|null;initialPhoto:V3Photo|null};
export function V3IntakeWizard({id,revision,grade,route,label,fields,payload,email,initialFiles,initialPhoto}:WizardProps){
 const ordinary=grade!=="honorary";
 const steps=ordinary?["Personal details","Academic / route information","Qualifications and experience","Financial sponsorship","Supporting documents","Review and declaration"]:["Nominator details","Nomination information","Supporting documents","Review and declaration"];
 const [step,setStep]=useState(0),[values,setValues]=useState<Record<string,string>>(()=>({...payload,name_order:payload.name_order||"first",funding_preference:payload.funding_preference||"self"}));
 const [files,setFiles]=useState(initialFiles),[photo,setPhoto]=useState(initialPhoto),[uploadBusy,setUploadBusy]=useState(false);
 const picker=(mode:"passport"|"documents")=><V3EvidencePicker id={id} route={route} fields={fields} files={files} photo={photo} mode={mode} onFiles={next=>{setFiles(next);setDeclared(false);}} onPhoto={setPhoto} onBusy={setUploadBusy}/>;
 const formRef=useRef<HTMLFormElement>(null),savingRef=useRef(false),savedSignature=useRef("");
 const [rev,setRev]=useState(revision),[saveStatus,setSaveStatus]=useState(""),[saving,setSaving]=useState(false);
 const stepKey="nimena-v3-step-a2:"+id;
 useEffect(()=>{try{const n=Number(sessionStorage.getItem(stepKey));if(Number.isInteger(n)&&n>=0&&n<steps.length)setStep(n);}catch{}},[stepKey,steps.length]);
 useEffect(()=>{if(formRef.current)savedSignature.current=JSON.stringify(Array.from(new FormData(formRef.current).entries()).filter(([k])=>k.startsWith("field_")));},[]);
 async function navigate(n:number){if(savingRef.current||uploadBusy||!formRef.current)return;const fd=new FormData(formRef.current);const signature=JSON.stringify(Array.from(fd.entries()).filter(([k])=>k.startsWith("field_")));
 if(signature!==savedSignature.current){savingRef.current=true;setSaving(true);setSaveStatus("Saving changes…");try{const r=await saveV3Draft(fd);if(!r.ok||r.revision===undefined){setSaveStatus(r.errors?.join(" ")||"Save failed. Your entries remain here. Retry Continue or Back.");return;}setRev(r.revision);savedSignature.current=signature;setSaveStatus("All changes saved");}catch{setSaveStatus("Save failed. Your entries remain here. Retry Continue or Back.");return;}finally{savingRef.current=false;setSaving(false);}}
 if(n!==steps.length-1)setDeclared(false);
 setStep(n);try{sessionStorage.setItem(stepKey,String(n));}catch{}}
 const [declared,setDeclared]=useState(payload.declaration==="accepted");
 const [confirmed,setConfirmed]=useState(payload.name_confirmed==="yes");
 const personal=ordinary?identityFields:[{field_key:"name",label:"Nominator name",required:true},{field_key:"contact",label:"Nominator contact information",required:true}];
 const allFields=[...personal,...fields];
 const set=(k:string,v:string)=>{setValues(old=>({...old,[k]:v}));setDeclared(false);if(["first_name","surname","other_names","name_order"].includes(k))setConfirmed(false);};
 const changeRecords=useCallback((key:RecordKey,raw:string)=>{setValues(old=>(old[key]||"[]")===raw?old:{...old,[key]:raw});setDeclared(false);},[]);
 const recordErrors=validateStructuredRecords(route,values,true);
 const missing=allFields.filter(f=>f.required&&(!values[f.field_key]?.trim()||(f.field_key==="dates"&&!/^\d{4}-\d{2}-\d{2} \/ \d{4}-\d{2}-\d{2}$/.test(values[f.field_key]))));
 const phoneValid=!ordinary||(/^[+0-9() .-]{7,30}$/.test(values.phone||"")&&(values.phone||"").replace(/[^0-9]/g,"").length>=7&&(values.phone||"").replace(/[^0-9]/g,"").length<=15);
 const complete=allFields.filter(f=>f.required&&values[f.field_key]?.trim()).length;
 const required=allFields.filter(f=>f.required).length;
 const full=certificateName(values);
 const sponsorshipNeeded=ordinary&&values.funding_preference!=="self";
 const sponsorshipComplete=!sponsorshipNeeded||(["benefactor_first","benefactor_surname","benefactor_email","benefactor_phone","benefactor_relationship","benefactor_purpose","benefactor_amount"].every(k=>values[k]?.trim())&&values.benefactor_consent==="yes"&&(values.funding_preference!=="organisation"||!!values.benefactor_organisation?.trim())&&values.benefactor_email?.trim().toLowerCase()!==email.toLowerCase()&&/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(values.benefactor_email||"")&&/^[+0-9() .-]{7,30}$/.test(values.benefactor_phone||"")&&(values.benefactor_phone||"").replace(/[^0-9]/g,"").length>=7&&(values.benefactor_phone||"").replace(/[^0-9]/g,"").length<=15&&Number(values.benefactor_amount)>0&&Number(values.benefactor_amount)<=100000000);
 const standardStatus=route!=="ST1"&&route!=="ST2"||!values.status||(["Admitted — awaiting commencement","Currently enrolled","Temporarily deferred","Completed — awaiting result","Completed — awaiting graduation","Graduated","Accepted — awaiting commencement","Currently in training","Completed — awaiting confirmation","Completed"].includes(values.status));
 const control=(f:Field)=>{const k=f.field_key;return <label className="nw-outlined-field" key={k}><span className="nw-field-caption">{f.label}{f.required?" *":""}</span>{k==="title"?<select value={values[k]||""} onChange={e=>set(k,e.target.value)}><option value="">Select title (optional)</option>{["Mr.","Mrs.","Miss","Ms.","Dr.","Engr.","Prof.","Other"].map(x=><option key={x}>{x}</option>)}</select>:k==="sex"?<select value={values[k]||""} onChange={e=>set(k,e.target.value)}><option value="">Select (optional)</option>{["Male","Female","Prefer not to say"].map(x=><option key={x}>{x}</option>)}</select>:k==="address"?<textarea maxLength={500} value={values[k]||""} onChange={e=>set(k,e.target.value)}/>:<input type={k==="birth_date"?"date":k==="phone"?"tel":"text"} maxLength={k==="phone"?30:150} autoComplete="off" value={values[k]||""} onChange={e=>set(k,e.target.value)}/>}</label>};
 return <form action={revisedAction} ref={formRef} className="nw-v3-intake">
 <input type="hidden" name="case_id" value={id}/><input type="hidden" name="revision" value={rev}/>
 {allFields.map(f=><input key={f.field_key} type="hidden" name={"field_"+f.field_key} value={values[f.field_key]||""}/>)}
 {ordinary&&<><input type="hidden" name="field_identity_schema" value="2"/><input type="hidden" name="field_name_order" value={values.name_order}/><input type="hidden" name="field_name_confirmed" value={confirmed?"yes":"no"}/><input type="hidden" name="field_funding_preference" value={values.funding_preference}/><input type="hidden" name="field_name" value={full||payload.name||""}/><input type="hidden" name="field_contact" value={values.phone||payload.contact||""}/></>}
 {ordinary&&<><input type="hidden" name="field_intake_ui" value="3"/>{route==="ST1"&&<input type="hidden" name="field_study_year" value={values.study_year||""}/>} {values.funding_preference!=="self"&&["benefactor_first","benefactor_surname","benefactor_email","benefactor_phone","benefactor_relationship","benefactor_organisation","benefactor_purpose","benefactor_amount","benefactor_consent"].map(k=><input key={k} type="hidden" name={"field_"+k} value={values[k]||""}/>)}</>}
 {applicableRecords(route).map(key=><input key={key} type="hidden" name={"field_"+key} value={values[key]||"[]"}/>)}
 {declared&&<input type="hidden" name="field_declaration" value="accepted"/>}
 <p>Step {step+1} of {steps.length} · {complete} of {required} required fields entered</p>
 <progress className="nw-v3-progress" aria-label="Required intake fields completed" value={complete} max={Math.max(1,required)}/>
 <IntakeSteps steps={steps} step={step} setStep={navigate} saving={saving||uploadBusy}/>
 <fieldset disabled={saving} className="nw-v3-step-body"><h3>{steps[step]}</h3>
 {step===0&&<>{ordinary?<>{picker("passport")}<p>Enter names as shown on your identification. Use fictional details in this preview.</p>{payload.name&&!payload.first_name&&!payload.surname&&<p className="nw-notice">Previously entered name: {payload.name}. Please separate and confirm the names; no automatic name splitting is used.</p>}{payload.contact&&!payload.phone&&<p>Previously entered contact: {payload.contact}. Enter the telephone number separately.</p>}<div className="nw-fields">{personal.slice(0,8).map(control)}</div>
 <article className="nw-qualification"><h3>Name arrangement for certification</h3><label><input type="radio" checked={values.name_order==="first"} onChange={()=>set("name_order","first")}/> First name – Other names – Surname</label><label><input type="radio" checked={values.name_order==="surname"} onChange={()=>set("name_order","surname")}/> Surname – First name – Other names</label><div className="nw-v3-name-preview"><small>Certificate name preview</small><h2>{full||"Your full name"}</h2></div><label><input type="checkbox" checked={confirmed} disabled={!values.first_name?.trim()||!values.surname?.trim()} onChange={e=>{setConfirmed(e.target.checked);setDeclared(false);}}/> I confirm the spelling and arrangement of my names.</label></article>
 <h3>Contact information</h3><div className="nw-fields"><label className="nw-outlined-field"><span className="nw-field-caption">Registered account email</span><input type="email" readOnly value={email}/></label>{personal.slice(8).map(control)}</div>{!phoneValid&&values.phone&&<p role="status">Enter a telephone number with 7–15 digits, optionally including country code.</p>}</>:<div className="nw-fields">{personal.map(control)}</div>}</>}
 {step===1&&<><div className="nw-fields">{fields.map(f=><RouteControl key={f.field_key} f={f} route={route} values={values} set={set}/>)}{route==="ST1"&&<StudyYear values={values} set={set}/>}</div><p>Use a standard catalogue entry wherever available. Unlisted entries remain subject to institutional review. Evidence references are not proof of authenticity.</p></>}
 {ordinary&&step===2&&<V3StructuredEditors route={route} values={values} onChange={changeRecords}/>}
 {ordinary&&step===3&&<><p>Financial support is optional and is not a professional endorsement.</p>{Object.entries(fundingLabels).map(([k,v])=><label key={k}><input type="radio" checked={values.funding_preference===k} onChange={()=>set("funding_preference",k)}/> {v}</label>)}{values.funding_preference!=="self"&&<BenefactorFields values={values} set={set} email={email}/>}</>}
 {step===steps.length-2&&picker("documents")}
 {step===steps.length-1&&<><V3ApplicationDocument label={label} route={route} id={id} revision={rev} grade={grade} fields={fields} values={{...values,declaration:declared?"accepted":""}} email={email} state="draft" photo={photo} files={files}/>{recordErrors.length>0&&<div role="alert"><p>Review the structured records:</p><ul>{recordErrors.map((error,j)=><li key={j}>{error}</li>)}</ul></div>}{missing.length>0&&<p role="status">Complete the required information: {missing.map(f=>friendlyLabel(f,route)).join(", ")}.</p>}{ordinary&&!confirmed&&<p>Confirm your certificate name in Personal details.</p>}{!phoneValid&&<p>Check the telephone number.</p>}{!sponsorshipComplete&&<p role="status">Complete the benefactor details and contact permission in Financial sponsorship.</p>}{!standardStatus&&<p role="status">Select a standard academic or training status.</p>}<label><input type="checkbox" checked={declared} onChange={e=>setDeclared(e.target.checked)}/> I affirm the information for this {label} is complete and accurate for the fictional test. Evidence references do not establish authenticity.</label><p>Validation locks the test intake and the uploaded document inventory. Malware scanning and independent verification remain separate. This is not a membership decision.</p></>}
 </fieldset><IntakeControls step={step} last={steps.length-1} setStep={navigate} saving={saving||uploadBusy} status={saveStatus} canLock={files!==null&&recordErrors.length===0&&missing.length===0&&declared&&phoneValid&&sponsorshipComplete&&standardStatus&&(!ordinary||confirmed)}/>
 <small>Changes save automatically when you use Continue, Back or the step navigation. If you leave without changing steps, unsaved edits may be lost.</small>
 </form>;
}
function IntakeSteps({steps,step,setStep,saving}:{steps:string[];step:number;setStep:(n:number)=>void;saving:boolean}){
 const {pending}=useFormStatus();
 return <nav className="nw-v3-steps" aria-label="Application intake steps">{steps.map((s,i)=><button type="button" key={s} disabled={pending||saving} aria-current={step===i?"step":undefined} onClick={()=>setStep(i)}>{i+1}. {s}</button>)}</nav>;
}
function IntakeControls({step,last,setStep,canLock,saving,status}:{step:number;last:number;setStep:(n:number)=>void;canLock:boolean;saving:boolean;status:string}){
 const {pending}=useFormStatus();
 return <div className="nw-v3-intake-controls"><span role="status" aria-live="polite">{status||"Changes save on step navigation."}</span><div>{step>0&&<button type="button" disabled={pending||saving} className="nw-secondary" onClick={()=>setStep(step-1)}>Back</button>}{step<last?<button type="button" disabled={pending||saving} className="nw-primary" onClick={()=>setStep(step+1)}>Continue</button>:<PendingButton className="nw-primary" name="op" value="ready" disabled={!canLock||saving} pendingLabel="Validating application…">Validate and lock test intake</PendingButton>}</div></div>;
}
