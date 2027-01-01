"use client";
import {PendingButton,PendingSpinner} from "@/components/pending-button";
import {useRef,useState} from "react";
import {v2UploadDocument,v2RemoveDocument} from "./v2-evidence-actions";
import {v2Action} from "./v2-actions";
import {testDocumentsReady} from "@/lib/v2-test-intake";
type Doc={category:string;name:string;size:number};
export function V2DocumentPicker({caseId,version,route,initial,categories,hasPhoto,back}:{caseId:string;version:number;route:string;initial:Doc[]|null;categories:Record<string,string>;hasPhoto:boolean;back:string}){
 const [docs,setDocs]=useState(initial||[]);
 const [category,setCategory]=useState("");
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState("");
 const [error,setError]=useState(false);
 const running=useRef(false);
 const ready=initial!==null&&hasPhoto&&testDocumentsReady(route,docs);
 async function upload(file:File){
 if(running.current)return;
 if(!category){setError(true);setMessage("Select an evidence category first.");return;}
 if(!["application/pdf","image/jpeg","image/png"].includes(file.type)||!file.size||file.size>3145728){setError(true);setMessage("Choose a PDF, JPG or PNG file of up to 3 MB.");return;}
 running.current=true;setBusy(true);setError(false);setMessage("Uploading "+file.name+"…");
 try{
 const data=new FormData();data.set("case_id",caseId);data.set("category",category);data.set("file",file);
 const result=await v2UploadDocument(data);
 if(result.error||!result.document){setError(true);setMessage(result.error||"Upload could not be confirmed.");}
 else{const doc=result.document;setDocs(old=>[...old,doc]);setMessage("Document uploaded successfully.");}
 }catch{setError(true);setMessage("Upload failed. Choose the document again to retry.");}
 finally{running.current=false;setBusy(false);}
 }
 async function remove(doc:Doc){
 if(running.current)return;
 running.current=true;setBusy(true);setError(false);setMessage("Removing document…");
 try{const result=await v2RemoveDocument(caseId,doc.category,doc.name);
 if(result.error){setError(true);setMessage(result.error);}
 else{setDocs(old=>old.filter(d=>d.category!==doc.category||d.name!==doc.name));setMessage("Document removed.");}
 }catch{setError(true);setMessage("Document removal failed. Please retry.");}
 finally{running.current=false;setBusy(false);}
 }
 return <div aria-busy={busy}>
 {initial===null?<p role="alert">Document storage unavailable. Refresh to retry.</p>:<>
 <div className="nw-fields nw-evidence-upload" style={{marginTop:16,rowGap:24}}>
 <label className="nw-outlined-field"><span className="nw-field-caption">Evidence category</span><select value={category} disabled={busy||docs.length>=20} onChange={e=>{setCategory(e.target.value);setMessage("");}}><option value="">Select category</option>{Object.entries(categories).map(([k,v])=><option key={k} value={k}>{v}</option>)}</select></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Choose document</span><input type="file" aria-label="Choose supporting document" accept=".pdf,.jpg,.jpeg,.png" disabled={!category||busy||docs.length>=20} onChange={e=>{const file=e.target.files?.[0];e.target.value="";if(file)void upload(file);}}/></label></div>
 {message&&<p role={error?"alert":"status"} style={error?{color:"#922f35"}:undefined}>{busy&&<PendingSpinner/>}{message}</p>}
 <h3 style={{marginTop:24}}>Uploaded documents ({docs.length}/20)</h3>
 {docs.map(d=><div className="nw-evidence-row" key={d.category+"/"+d.name}><div style={{minWidth:0,overflowWrap:"anywhere"}}><strong>{d.name.slice(37)}</strong><p>{categories[d.category]} · {Math.ceil(d.size/1024)} KB · Pending verification</p></div><button type="button" disabled={busy} className="nw-remove-qualification" onClick={()=>void remove(d)}>Remove</button></div>)}
 </>}
 <div className="nw-save"><a href={back}>Back</a><form action={v2Action} onSubmit={e=>{if(running.current||!ready)e.preventDefault();}}><input type="hidden" name="operation" value="save"/><input type="hidden" name="case_id" value={caseId}/><input type="hidden" name="version" value={version}/><input type="hidden" name="section" value="documents"/><PendingButton pendingLabel="Saving documents…" className="nw-primary" disabled={!ready||busy}>Continue →</PendingButton></form></div>
 </div>;
}
