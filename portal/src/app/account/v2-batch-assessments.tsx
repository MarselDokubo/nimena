"use client";
import {useActionState,useState} from "react";
import {PendingButton} from "@/components/pending-button";
import {saveDocumentAssessments,type BatchAssessmentState} from "./v2-assessment-actions";
type DocumentRow={id:string;label:string;filename:string;securityLabel:string;downloadUrl?:string;assessment?:{outcome:string;note:string;assessedAt:string}};
type Entry={outcome:string;note:string};
const initial:BatchAssessmentState={status:"idle",message:""};
export function V2BatchAssessments({id,version,documents}:{id:string;version:number;documents:DocumentRow[]}){
 const [edits,setEdits]=useState<Record<string,Entry>>({});
 const [state,action,pending]=useActionState(saveDocumentAssessments,initial);
 const saved=(d:DocumentRow):Entry=>({outcome:d.assessment?.outcome||"",note:d.assessment?.note||""});
 const entry=(d:DocumentRow)=>edits[d.id]||saved(d);
 const changed=documents.filter(d=>entry(d).outcome!==saved(d).outcome||entry(d).note.trim()!==saved(d).note.trim());
 const rows=changed.filter(d=>["accepted_for_test","needs_information"].includes(entry(d).outcome)&&entry(d).note.trim().length>=3&&entry(d).note.trim().length<=2000).map(d=>({evidence_id:d.id,outcome:entry(d).outcome,note:entry(d).note.trim()}));
 const incomplete=changed.length-rows.length;
 return <form action={action} className="nw-print-controls" style={{marginTop:16}}>
 <input type="hidden" name="case_id" value={id}/><input type="hidden" name="version" value={version}/><input type="hidden" name="assessments" value={JSON.stringify(rows)}/>
 {documents.map(d=><article key={d.id} className="nw-qualification" style={{marginBottom:16}}>
 <div className="nw-evidence-row"><div style={{minWidth:0,overflowWrap:"anywhere"}}><strong>{d.label}</strong><p>{d.filename} · {d.securityLabel}</p>{d.assessment&&<p style={{color:d.assessment.outcome==="accepted_for_test"?"#216044":"#81541b"}}><strong>{d.assessment.outcome==="accepted_for_test"?"Accepted for review":"Additional information required"}</strong> · {d.assessment.assessedAt} WAT</p>}</div>{d.downloadUrl&&<a className="nw-secondary" href={d.downloadUrl}>Download</a>}</div>
 <div className="nw-fields" style={{rowGap:24,marginTop:20}}><label className="nw-outlined-field"><span className="nw-field-caption">Document assessment</span><select disabled={pending} value={entry(d).outcome} onChange={e=>setEdits(old=>({...old,[d.id]:{...entry(d),outcome:e.target.value}}))}><option value="">Select outcome</option><option value="accepted_for_test">Accept document for review</option><option value="needs_information">Additional information required</option></select></label><label className="nw-outlined-field"><span className="nw-field-caption">Assessment notes</span><textarea disabled={pending} maxLength={2000} rows={3} value={entry(d).note} onChange={e=>setEdits(old=>({...old,[d.id]:{...entry(d),note:e.target.value}}))}/></label></div>
 {changed.some(x=>x.id===d.id)&&<p style={{fontSize:13,color:"#526575"}}>{rows.some(x=>x.evidence_id===d.id)?"Ready to save":"Incomplete — select an outcome and enter at least 3 characters of notes."}</p>}
 </article>)}
 <div style={{borderTop:"1px solid #dce5eb",paddingTop:16}}><p role="status"><strong>{rows.length} assessment{rows.length===1?"":"s"} ready to save.</strong>{incomplete>0?" "+incomplete+" unfinished assessment"+(incomplete===1?" stays":"s stay")+" on this page and will not be saved yet.":""} Previously saved, unchanged assessments will not be recorded again.</p>
 <label style={{display:"flex",alignItems:"center",gap:10,margin:"18px 0"}}><input type="checkbox" name="conflict_free" required style={{width:18,height:18,margin:0,flexShrink:0}}/>I have reviewed the documents whose assessments I am saving and declare no conflict of interest.</label>
 {state.status!=="idle"&&<p role={state.status==="error"?"alert":"status"} style={{color:state.status==="error"?"#a33a32":"#216044"}}>{state.message}</p>}
 <PendingButton pendingLabel="Saving assessments…" className="nw-primary" disabled={rows.length===0}>Save all assessments</PendingButton></div>
 </form>;
}
