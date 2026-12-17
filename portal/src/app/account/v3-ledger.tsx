"use client";
import {useState} from "react";
import {CM3Totals} from "./v3-cm3-calculator";
import {PendingButton} from "@/components/pending-button";
import {revisedAction} from "./v3-actions";
type Row={kind:"Sea"|"Shore";source_start:string;source_end:string;start:string;end:string;eligible:string;senior:string;asset:string;role:string;evidence:string;working:string;senior_working:string;verification:string;verified:string;comparable:string};
const empty=():Row=>({kind:"Sea",source_start:"",source_end:"",start:"",end:"",eligible:"",senior:"0",asset:"",role:"",evidence:"",working:"",senior_working:"",verification:"",verified:"",comparable:""});
export function V3Ledger({id,revision,methods=[]}:{id:string;revision:number;methods?:{code:string;description:string;authority:string}[]}){
 const [rows,setRows]=useState<Row[]>([empty()]);
 const [anchor,setAnchor]=useState(""),[cutoff,setCutoff]=useState(""),[evidence,setEvidence]=useState(""),[method,setMethod]=useState("");
 const set=(i:number,k:keyof Row,v:string)=>setRows(rs=>rs.map((r,j)=>j===i?{...r,[k]:v,...(k==="kind"&&v==="Shore"?{senior:"0"}:{})}:r));
 const report={anchor,cutoff,anchor_evidence:evidence,method,rows:rows.map(r=>({...r,eligible:r.eligible.trim()===""?null:Number(r.eligible),senior:r.senior.trim()===""?null:Number(r.senior)}))};
 return <form action={revisedAction}><input type="hidden" name="op" value="cm3"/><input type="hidden" name="case_id" value={id}/><input type="hidden" name="revision" value={revision}/><input type="hidden" name="report" value={JSON.stringify(report)}/>
 <p>Enter reviewer-calculated months from accepted intervals. Totals update immediately as you enter the values. Evidence and independent verification remain required.</p><CM3Totals rows={rows}/>
 <label className="nw-outlined-field"><span className="nw-field-caption">Watchkeeper qualification date</span><input type="date" required value={anchor} onChange={e=>setAnchor(e.target.value)}/></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Assessment cut-off</span><input type="date" required value={cutoff} onChange={e=>setCutoff(e.target.value)}/></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Anchor evidence reference</span><input required value={evidence} onChange={e=>setEvidence(e.target.value)}/></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Accepted month method and working reference</span><select required value={method} onChange={e=>setMethod(e.target.value)}><option value="">Select approved month method</option>{methods.map(m=><option key={m.code} value={m.code}>{m.code} · {m.description} · {m.authority}</option>)}</select></label>
 {rows.map((r,i)=><fieldset className="nw-qualification" key={i}><legend>Service period {i+1}</legend><label className="nw-outlined-field"><span className="nw-field-caption">Service category</span><select value={r.kind} onChange={e=>set(i,"kind",e.target.value)}><option>Sea</option><option>Shore</option></select></label>
 {(["source_start","source_end","start","end"] as const).map(k=><label className="nw-outlined-field" key={k}><span className="nw-field-caption">{k.replaceAll("_"," ")}</span><input type="date" required value={r[k]} onChange={e=>set(i,k,e.target.value)}/></label>)}
 {(["eligible","senior"] as const).map(k=><label className="nw-outlined-field" key={k}><span className="nw-field-caption">{k==="eligible"?"Eligible months":"Responsible sea subset months"}</span><input type="number" min="0" step="any" required disabled={k==="senior"&&r.kind==="Shore"} value={r[k]} onChange={e=>set(i,k,e.target.value)}/></label>)}
 {(["asset","role","evidence","working","senior_working","verification"] as const).map(k=><label className="nw-outlined-field" key={k}><span className="nw-field-caption">{k.replaceAll("_"," ")}</span><textarea required={k!=="senior_working"||Number(r.senior)>0} value={r[k]} onChange={e=>set(i,k,e.target.value)}/></label>)}
 <label><input type="checkbox" required checked={r.verified==="yes"} onChange={e=>set(i,"verified",e.target.checked?"yes":"")}/> I verified this period and its working against the evidence.</label>
 {r.kind==="Shore"&&<label><input type="checkbox" required checked={r.comparable==="yes"} onChange={e=>set(i,"comparable",e.target.checked?"yes":"")}/> Comparable technical responsibility verified.</label>}
 {rows.length>1&&<button type="button" className="nw-secondary" onClick={()=>setRows(a=>a.filter((_,j)=>j!==i))}>Remove period</button>}</fieldset>)}
 <button type="button" className="nw-secondary" disabled={rows.length>=200} onClick={()=>setRows(a=>[...a,empty()])}>Add service period</button><p><label><input type="checkbox" name="conflict_free" value="yes" required/> No conflict of interest.</label></p><PendingButton className="nw-primary" pendingLabel="Processing…">Calculate and save reviewer report</PendingButton></form>
}
