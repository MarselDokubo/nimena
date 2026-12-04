"use client";
import {useActionState} from "react";
import {uploadPassport,removePassport} from "./evidence-actions";
export function PassportPanel({photo,notice}:{photo:{name:string;src:string}|null;notice?:string}){
 const [state,action,pending]=useActionState(uploadPassport,{error:""});
 return <section className="nw-card nw-passport-panel"><h2>Passport photograph</h2><p>Upload a passport-style portrait, not a passport identity page. Use a fictional test image during controlled testing.</p>
 {notice&&<p role="status">{notice==="photo_uploaded"?"Photograph uploaded.":notice==="photo_removed"?"Photograph removed.":"Photograph operation failed."}</p>}
 {photo?<div className="nw-photo-row"><img className="nw-passport" src={photo.src} alt="Applicant passport photograph"/><form action={removePassport}><input type="hidden" name="name" value={photo.name}/><button className="nw-remove-qualification" type="submit">Remove photograph</button></form></div>:<form action={action}><label className="nw-outlined-field"><span className="nw-field-caption">Passport photograph</span><input name="photo" type="file" accept="image/jpeg,image/png" required disabled={pending}/></label><p>JPG or PNG · Maximum 3 MB</p>{state.error&&<p role="alert">{state.error}</p>}<button className="nw-primary" disabled={pending}>{pending?"Uploading…":"Upload photograph"}</button></form>}
 </section>
}
export function PrintApplication(){return <button className="nw-primary" type="button" onClick={()=>window.print()}>Print / Save as PDF</button>}
