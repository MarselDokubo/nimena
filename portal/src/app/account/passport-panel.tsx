"use client";
import {useActionState,useState,useEffect} from "react";
import {uploadPassport,removePassport} from "./evidence-actions";
export function PassportPanel({photo,notice}:{photo:{name:string;src:string}|null;notice?:string}){
 const [state,action,pending]=useActionState(uploadPassport,{error:""});
 const [file,setFile]=useState<File|null>(null);
 const [preview,setPreview]=useState("");
 useEffect(()=>{if(!file){setPreview("");return;}const url=URL.createObjectURL(file);setPreview(url);return ()=>URL.revokeObjectURL(url)},[file]);
 return <section className="nw-passport-panel nw-passport-compact"><h2>Passport photograph</h2>
 {photo?<div className="nw-passport-control"><img className="nw-passport" src={photo.src} alt="Applicant passport photograph"/><form action={removePassport}><input type="hidden" name="name" value={photo.name}/><button className="nw-remove-qualification" type="submit">Remove</button></form></div>:<form action={action} className="nw-passport-control"><label className="nw-passport nw-photo-picker"><input name="photo" type="file" accept="image/jpeg,image/png" required disabled={pending} aria-label="Choose passport photograph" onChange={e=>setFile(e.target.files?.[0]||null)}/>{preview?<img src={preview} alt="Selected photograph"/>:<span><svg viewBox="0 0 24 24" width="28" height="28" fill="none" stroke="currentColor" strokeWidth="1.5" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg>Choose photo</span>}</label><small>JPG or PNG · 3 MB max</small><button className="nw-primary" disabled={pending||!file}>{pending?"Uploading…":"Upload"}</button></form>}
 {state.error&&<p role="alert">{state.error}</p>}
 {notice&&<p role="status">{notice==="photo_uploaded"?"Photograph uploaded.":notice==="photo_removed"?"Photograph removed.":"Photograph operation failed."}</p>}
 </section>
}
export function PrintApplication(){return <button className="nw-primary" type="button" onClick={()=>window.print()}>Print / Save as PDF</button>}
