"use client";
import {PendingSpinner,PendingButton} from "@/components/pending-button";
import {useState,useRef} from "react";
import {useRouter} from "next/navigation";
import {uploadEvidence,removeEvidence} from "./evidence-actions";
type Evidence={category:string;name:string;size:number};
type Queued={id:number;file:File;category:string;error:string};
export function EvidencePanel({files,categories,suggestions,notice,backHref,nextHref}:{files:Evidence[]|null;categories:Record<string,string>;suggestions:string[];notice?:string;backHref:string;nextHref:string}){
 const router=useRouter();
 const [queue,setQueue]=useState<Queued[]>([]);
 const [category,setCategory]=useState("");
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState("");
 const [recent,setRecent]=useState<Evidence[]>([]);
 const [progress,setProgress]=useState("");
 const running=useRef(false);
 const serial=useRef(0);
 const uploaded=[...(files||[]),...recent.filter(x=>!files?.some(f=>f.name===x.name&&f.category===x.category))];
 function add(selected:FileList|null){
   if(!selected||running.current)return;
   const incoming=Array.from(selected);
   const room=Math.max(0,20-uploaded.length-queue.length);
   if(incoming.length>room){setMessage("Select no more than "+room+" additional documents.");return;}
   setQueue(old=>[...old,...incoming.map(file=>({id:serial.current++,file,category,error:file.size===0||file.size>3145728?"File must be between 1 byte and 3 MB.":!["application/pdf","image/jpeg","image/png"].includes(file.type)?"Use PDF, JPG or PNG.":""}))]);
   setMessage("");
 }
 async function uploadAll(){
   if(running.current)return;
   if(!queue.length){router.push(nextHref);return;}
   if(queue.some(q=>!q.category)){setMessage("Select an evidence category for every document.");return;}
   running.current=true;setBusy(true);setMessage("");
   let success=0,failed=0;
   try{
     for(const [i,q] of queue.entries()){
       setProgress("Uploading "+(i+1)+" of "+queue.length+"…");
       try{
         const form=new FormData();form.set("category",q.category);form.set("file",q.file);
         const result=await uploadEvidence(form);
         if(result.file&&!result.error){const file=result.file;setRecent(old=>[...old,file]);setQueue(old=>old.filter(x=>x.id!==q.id));success++;}
         else{setQueue(old=>old.map(x=>x.id===q.id?{...x,error:result.error||"Upload failed."}:x));failed++;}
       }catch{setQueue(old=>old.map(x=>x.id===q.id?{...x,error:"Upload could not be confirmed. Check uploaded documents before retrying."}:x));failed++;}
     }
     setMessage(success+" uploaded"+(failed?", "+failed+" unsuccessful. Review the remaining files.": " successfully."));
     if(failed===0){router.push(nextHref);return;}
     router.refresh();
   }finally{running.current=false;setBusy(false);setProgress("");}
 }
 if(!files)return <p role="alert">Document storage is unavailable. Please retry.</p>;
 return <>
 <p>Use test documents only.</p>
 {suggestions.length>0&&<div className="nw-policy-guidance"><h3>Suggested evidence</h3><ul>{suggestions.map(s=><li key={s}>{categories[s]}</li>)}</ul></div>}
 {notice&&<p role="status" className="nw-notice">{notice==="uploaded"?"Document uploaded.":notice==="removed"?"Document removed.":"The document operation could not be completed."}</p>}
 {message&&<p role="status" className="nw-notice">{message}</p>}
 <div className="nw-evidence-upload"><fieldset disabled={busy} style={{border:0,padding:0,margin:0,minWidth:0}}>
 <div className="nw-fields"><label className="nw-outlined-field"><span className="nw-field-caption">Evidence category</span><select value={category} onChange={e=>setCategory(e.target.value)}><option value=""></option>{Object.entries(categories).map(([id,label])=><option key={id} value={id}>{label}</option>)}</select></label><label className="nw-outlined-field"><span className="nw-field-caption">Documents</span><input type="file" multiple accept=".pdf,.jpg,.jpeg,.png" disabled={uploaded.length+queue.length>=20} onChange={e=>{add(e.target.files);e.target.value=""}}/></label></div>
 <p>PDF, JPG or PNG · Maximum 3 MB per file · {uploaded.length} of 20 documents uploaded</p>
 {queue.length>0&&<div className="nw-evidence-list"><h3>Selected documents ({queue.length})</h3>{queue.map(q=><div className="nw-evidence-row" key={q.id}><div style={{flex:1}}><strong>{q.file.name}</strong><p>{Math.ceil(q.file.size/1024)} KB</p><label className="nw-outlined-field"><span className="nw-field-caption">Evidence category</span><select value={q.category} onChange={e=>setQueue(old=>old.map(x=>x.id===q.id?{...x,category:e.target.value}:x))}><option value=""></option>{Object.entries(categories).map(([id,label])=><option key={id} value={id}>{label}</option>)}</select></label>{q.error&&<p role="alert">{q.error}</p>}</div><button type="button" className="nw-remove-qualification" onClick={()=>setQueue(old=>old.filter(x=>x.id!==q.id))}>Remove</button></div>)}</div>}
 </fieldset></div>
 <h2>Uploaded documents</h2>{uploaded.length===0?<p>No documents uploaded.</p>:<div className="nw-evidence-list">{uploaded.map(f=><div className="nw-evidence-row" key={f.category+"/"+f.name}><div><strong>{f.name.slice(37)}</strong><p>{categories[f.category]} · {Math.ceil(f.size/1024)} KB · Not verified</p></div><form action={removeEvidence} onSubmit={e=>{if(busy||!window.confirm("Remove this uploaded document?"))e.preventDefault()}}><input type="hidden" name="category" value={f.category}/><input type="hidden" name="name" value={f.name}/><PendingButton disabled={busy} className="nw-remove-qualification" pendingLabel="Removing…">Remove</PendingButton></form></div>)}</div>}
 <div className="nw-save"><a href={backHref} onClick={e=>{if(busy||queue.length&&!window.confirm("Leave without uploading selected documents?"))e.preventDefault()}}>Back</a><button className="nw-primary" type="button" disabled={busy} onClick={uploadAll}>{busy?<><PendingSpinner/>{progress||"Uploading…"}</>:"Continue →"}</button></div>
 </>;
}
