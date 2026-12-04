"use client";
import {useActionState} from "react";
import {uploadEvidence,removeEvidence} from "./evidence-actions";
type Evidence={category:string;name:string;size:number};
export function EvidencePanel({files,categories,suggestions,notice}:{files:Evidence[]|null;categories:Record<string,string>;suggestions:string[];notice?:string}){
 const [state,action,pending]=useActionState(uploadEvidence,{error:""});
 if(!files)return <p role="alert">Document storage is unavailable. Please retry.</p>;
 return <>
 <p>Upload fictional test documents only. Suggested evidence is based on your preferred route and is not a confirmed mandatory checklist.</p>
 {suggestions.length>0&&<div className="nw-policy-guidance"><h3>Suggested evidence</h3><ul>{suggestions.map(s=><li key={s}>{categories[s]}</li>)}</ul></div>}
 {notice&&<p role="status" className="nw-notice">{notice==="uploaded"?"Document uploaded.":notice==="removed"?"Document removed.":"The document operation could not be completed."}</p>}
 {state.error&&<p role="alert" className="nw-notice">{state.error}</p>}
 <form action={action} className="nw-evidence-upload"><fieldset disabled={pending||files.length>=20} style={{border:0,padding:0,margin:0,minWidth:0}}>
 <div className="nw-fields"><label className="nw-outlined-field"><span className="nw-field-caption">Evidence category</span><select name="category" required defaultValue=""><option value=""></option>{Object.entries(categories).map(([id,label])=><option key={id} value={id}>{label}</option>)}</select></label><label className="nw-outlined-field"><span className="nw-field-caption">Document</span><input name="file" type="file" accept=".pdf,.jpg,.jpeg,.png" required/></label></div>
 <p>PDF, JPG or PNG · Maximum 3 MB per file · {files.length} of 20 documents</p><button className="nw-primary" type="submit">{pending?"Uploading…":"Upload document"}</button></fieldset></form>
 <h2>Uploaded documents</h2>{files.length===0?<p>No documents uploaded.</p>:<div className="nw-evidence-list">{files.map(f=><div className="nw-evidence-row" key={f.category+"/"+f.name}><div><strong>{f.name.slice(37)}</strong><p>{categories[f.category]} · {Math.ceil(f.size/1024)} KB · Not verified</p></div><form action={removeEvidence} onSubmit={e=>{if(!window.confirm("Remove this uploaded document?"))e.preventDefault()}}><input type="hidden" name="category" value={f.category}/><input type="hidden" name="name" value={f.name}/><button className="nw-remove-qualification" type="submit">Remove</button></form></div>)}</div>}
 </>;
}
