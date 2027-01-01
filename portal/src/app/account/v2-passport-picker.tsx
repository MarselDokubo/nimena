"use client";
import {PendingSpinner} from "@/components/pending-button";
import {useRef,useState} from "react";
import {v2UploadPassport,v2RemovePassport} from "./v2-evidence-actions";
type Photo={name:string;src:string};
export function V2PassportPicker({caseId,initial}:{caseId:string;initial:Photo|null}){
 const [photo,setPhoto]=useState(initial);
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState("");
 const [error,setError]=useState(false);
 const running=useRef(false);
 async function upload(file:File){
 if(running.current)return;
 if(!["image/jpeg","image/png"].includes(file.type)||!file.size||file.size>3145728){setError(true);setMessage("Choose a JPG or PNG photograph of up to 3 MB.");return;}
 running.current=true;setBusy(true);setMessage("Uploading photograph…");setError(false);
 try{
 const form=new FormData();form.set("case_id",caseId);form.set("file",file);
 const result=await v2UploadPassport(form);
 if(result.error||!result.photo){setError(true);setMessage(result.error||"Upload could not be confirmed.");}
 else{setPhoto(result.photo);setMessage("Photograph uploaded successfully.");}
 }catch{setError(true);setMessage("Upload failed. Please choose the photograph again.");}
 finally{running.current=false;setBusy(false);}
 }
 async function remove(){
 if(!photo||running.current)return;
 running.current=true;setBusy(true);setError(false);setMessage("Removing photograph…");
 try{const result=await v2RemovePassport(caseId,photo.name);
 if(result.error){setError(true);setMessage(result.error);}
 else{setPhoto(null);setMessage("Photograph removed.");}
 }catch{setError(true);setMessage("Removal failed. Please retry.");}
 finally{running.current=false;setBusy(false);}
 }
 return <section className="nw-passport-panel nw-passport-compact" aria-busy={busy}><h3>Passport photograph</h3><div className="nw-passport-control">{photo?<><img className="nw-passport" src={photo.src} alt="Applicant passport photograph"/><button type="button" disabled={busy} className="nw-remove-qualification" onClick={remove}>{busy?"Removing…":"Remove photograph"}</button></>:<label className="nw-passport nw-photo-picker"><input type="file" accept="image/jpeg,image/png" disabled={busy} aria-label="Choose passport photograph" onChange={e=>{const file=e.target.files?.[0];e.target.value="";if(file)void upload(file);}}/><span><svg viewBox="0 0 24 24" width="28" height="28" fill="none" stroke="currentColor" strokeWidth="1.5" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg>{busy?"Uploading…":"Choose photo"}</span></label>}<small>JPG or PNG · 3 MB maximum</small></div>{message&&<p role={error?"alert":"status"} style={error?{color:"#922f35"}:undefined}>{busy&&<PendingSpinner/>}{message}</p>}</section>;
}
