"use client";
import {useRef,useState} from "react";
import {PendingSpinner} from "@/components/pending-button";
import {v3UploadEvidence,v3RemoveEvidence} from "./v3-evidence-actions";
import type {V3File,V3Photo} from "./v3-evidence-types";
import {type IntakeField} from "./v3-controls";
import {evidencePrompts} from "./v3-evidence-requirements";
// Retains V2's compact photo picker, document category selector, progress and removal controls.
export function V3EvidencePicker({id,route,fields,files,photo,mode,onFiles,onPhoto,onBusy}:{id:string;route:string;fields:IntakeField[];files:V3File[]|null;photo:V3Photo|null;mode:"passport"|"documents";onFiles:(f:V3File[])=>void;onPhoto:(p:V3Photo|null)=>void;onBusy:(b:boolean)=>void}){
 const [category,setCategory]=useState(""),[busy,setBusy]=useState(false),[message,setMessage]=useState(""),[error,setError]=useState(false);
 const running=useRef(false),passport=mode==="passport",docs=(files||[]).filter(x=>x.criterion!=="passport");
 async function upload(file:File){
 if(running.current||!files)return;
 const kind=passport?"passport":category;
 if(!kind){setMessage("Select the requirement this document supports.");setError(true);return;}
 if(!file.size||file.size>3145728||!(passport?["image/jpeg","image/png"]:["application/pdf","image/jpeg","image/png"]).includes(file.type)){setError(true);setMessage("Choose an allowed file of up to 3 MB.");return;}
 running.current=true;setBusy(true);onBusy(true);setError(false);setMessage("Uploading "+file.name+"…");
 try{const form=new FormData();form.set("case_id",id);form.set("criterion",kind);form.set("file",file);
 const r=await v3UploadEvidence(form);if(r.error||!r.document){setError(true);setMessage(r.error||"Upload could not be confirmed.");}
 else{onFiles([...files,r.document]);if(r.photo)onPhoto(r.photo);setMessage("Uploaded — awaiting security scan and verification.");}
 }catch{setError(true);setMessage("Upload could not be confirmed. Refresh before retrying.");}
 finally{running.current=false;setBusy(false);onBusy(false);}
 }
 async function remove(f:V3File){
 if(running.current||!files)return;
 running.current=true;setBusy(true);onBusy(true);setError(false);setMessage("Removing document…");
 try{const r=await v3RemoveEvidence(id,f.criterion,f.name);if(r.error){setError(true);setMessage(r.error);}else{onFiles(files.filter(x=>x.name!==f.name||x.criterion!==f.criterion));if(f.criterion==="passport")onPhoto(null);setMessage("Document removed from draft.");}}
 catch{setError(true);setMessage("Removal could not be confirmed. Refresh before retrying.");}
 finally{running.current=false;setBusy(false);onBusy(false);}
 }
 if(files===null)return <p role="alert">Document storage unavailable. Refresh before uploading or submitting.</p>;
 const portrait=files.find(x=>x.criterion==="passport"),prompts=evidencePrompts(route,fields);
 return <section aria-busy={busy} className={passport?"nw-passport-panel nw-passport-compact":"nw-evidence-upload"}>
 {passport?<><h3>Passport photograph</h3><div className="nw-passport-control">{portrait?<>{photo?<img className="nw-passport" src={photo.src} alt="Applicant passport photograph"/>:<p>Photograph uploaded — preview unavailable.</p>}<button type="button" disabled={busy} className="nw-remove-qualification" onClick={()=>void remove(portrait)}>Remove photograph</button></>:<label className="nw-passport nw-photo-picker"><input type="file" accept="image/jpeg,image/png" disabled={busy} aria-label="Choose passport photograph" onChange={e=>{const f=e.target.files?.[0];e.target.value="";if(f)void upload(f);}}/><span>+ Choose photo</span></label>}<small>JPG or PNG · 3 MB maximum</small></div></>:<>
 <p>Upload evidence for your selected admission pathway. Some requirements can also be met using accepted internal records or independently verifiable references. Uploading a document does not verify it.</p><div className="nw-policy-guidance"><h3>Evidence for your pathway</h3><ul>{prompts.map(p=><li key={p.criterion}>{p.label} — {p.applicability==="required"?"Evidence required":p.applicability==="alternative"?"Accepted alternative":p.applicability==="conditional"?"Where applicable":"Optional"}</li>)}</ul>{route==="GM2"&&<p>Approved training and/or qualifying verified service may satisfy the experience component. The watchkeeper qualification remains separate.</p>}</div>
 <div className="nw-fields" style={{rowGap:24}}><label className="nw-outlined-field"><span className="nw-field-caption">Requirement supported</span><select value={category} disabled={busy||docs.length>=20} onChange={e=>setCategory(e.target.value)}><option value="">Select requirement</option>{prompts.map(p=><option key={p.criterion} value={p.criterion}>{p.label}</option>)}</select></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Choose document</span><input type="file" accept=".pdf,.jpg,.jpeg,.png" disabled={!category||busy||docs.length>=20} onChange={e=>{const f=e.target.files?.[0];e.target.value="";if(f)void upload(f);}}/></label></div><small>PDF, JPG or PNG · 3 MB maximum per file</small>
 <h3>Uploaded documents ({docs.length}/20)</h3>{!docs.length&&<p>No supporting documents uploaded.</p>}{docs.map(f=><div key={f.criterion+"/"+f.name} className="nw-evidence-row"><div style={{minWidth:0,overflowWrap:"anywhere"}}><strong>{f.name.slice(37)}</strong><p>{prompts.find(x=>x.criterion===f.criterion)?.label||fields.find(x=>x.field_key===f.criterion)?.label||f.criterion} · {Math.ceil(f.size/1024)} KB · Pending scan and verification</p></div><button type="button" disabled={busy} className="nw-remove-qualification" onClick={()=>void remove(f)}>Remove</button></div>)}</>}
 {message&&<p role={error?"alert":"status"}>{busy&&<PendingSpinner/>}{message}</p>}</section>;
}
