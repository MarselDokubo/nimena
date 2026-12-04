"use client";
import { useState } from "react";
export type Qualification={institution:string;qualification:string;discipline:string;award_year:string;status:string};
const blank=():Qualification=>({institution:"",qualification:"",discipline:"",award_year:"",status:"awarded"});
export function QualificationEditor({initial,legacy}:{initial:Qualification[];legacy:string}){
 const [rows,setRows]=useState(()=>initial.length?initial.map((q,i)=>({...q,id:i})): [{...blank(),id:0}]);
 const [next,setNext]=useState(rows.length);
 const update=(id:number,field:keyof Qualification,value:string)=>setRows(old=>old.map(q=>q.id===id?{...q,[field]:value}:q));
 return <><p>Enter each qualification separately. If you are currently studying, select In progress.</p>
 {legacy&&<details className="nw-policy-guidance"><summary>Previously saved qualification notes</summary><p style={{whiteSpace:"pre-wrap"}}>{legacy}</p><p>Use these notes to complete the structured records. Your original notes are retained.</p></details>}
 <input type="hidden" name="qualification_records" value={JSON.stringify(rows.map(({id,...q})=>q))}/>
 {rows.map((q,i)=><fieldset className="nw-qualification" key={q.id}><legend>Qualification {i+1}</legend><div className="nw-fields">
 <label className="nw-outlined-field"><span className="nw-field-caption">Institution</span><input required maxLength={200} value={q.institution} onChange={e=>update(q.id,"institution",e.target.value)} placeholder="Name of institution"/></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Qualification</span><input required maxLength={150} value={q.qualification} onChange={e=>update(q.id,"qualification",e.target.value)} placeholder="e.g. B.Eng., HND, Diploma"/></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Course or discipline</span><input required maxLength={150} value={q.discipline} onChange={e=>update(q.id,"discipline",e.target.value)} placeholder="e.g. Marine Engineering"/></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Status</span><select value={q.status} onChange={e=>{update(q.id,"status",e.target.value);if(e.target.value==="in_progress")update(q.id,"award_year","")}}><option value="awarded">Awarded</option><option value="in_progress">In progress</option></select></label>
 {q.status==="awarded"&&<label className="nw-outlined-field"><span className="nw-field-caption">Year awarded</span><input required type="number" min={1900} max={new Date().getFullYear()} step={1} value={q.award_year} onChange={e=>update(q.id,"award_year",e.target.value)} placeholder="e.g. 2024"/></label>}
 </div><button type="button" className="nw-remove-qualification" onClick={()=>setRows(old=>old.filter(r=>r.id!==q.id))}>Remove qualification</button></fieldset>)}
 <button type="button" className="nw-add-qualification" disabled={rows.length>=30} onClick={()=>{setRows(old=>[...old,{...blank(),id:next}]);setNext(n=>n+1)}}>+ Add qualification</button>
 {rows.length===0&&<p>No qualification records entered. You may continue and return later.</p>}
 </>;
}
