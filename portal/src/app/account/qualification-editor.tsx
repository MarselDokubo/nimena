"use client";
import { useState,useEffect } from "react";
import {AcademicSelect} from "./academic-select";
import {academicFields,canonicalAcademicValue} from "@/lib/academic-catalog";
export type Qualification={institution:string;qualification:string;discipline:string;award_year:string;status:string};
const blank=():Qualification=>({institution:"",qualification:"",discipline:"",award_year:"",status:"awarded"});
export function QualificationEditor({initial,legacy,controlled=false,onRecordsChange}:{initial:Qualification[];legacy:string;controlled?:boolean;onRecordsChange?:(raw:string)=>void}){
 const [rows,setRows]=useState(()=>initial.length?initial.map((q,i)=>({...q,...(controlled?Object.fromEntries(academicFields.map(k=>[k,canonicalAcademicValue(k,q[k])||q[k]])):{}),id:i})):onRecordsChange?[]:[{...blank(),id:0}]);
 const [next,setNext]=useState(rows.length);
 const update=(id:number,field:keyof Qualification,value:string)=>setRows(old=>old.map(q=>q.id===id?{...q,[field]:value}:q));
 const serialized=JSON.stringify(rows.map(({id,...q})=>controlled?{...q,...Object.fromEntries(academicFields.map(k=>[k,canonicalAcademicValue(k,q[k])||q[k].trim()])),catalog_review_fields:academicFields.filter(k=>!canonicalAcademicValue(k,q[k]))}:q));
 useEffect(()=>{onRecordsChange?.(serialized);},[serialized,onRecordsChange]);
 return <><p>Enter each qualification separately. If you are currently studying, select In progress.</p>
 {legacy&&<details className="nw-policy-guidance"><summary>Previously saved qualification notes</summary><p style={{whiteSpace:"pre-wrap"}}>{legacy}</p><p>Use these notes to complete the structured records. Your original notes are retained.</p></details>}
 <input type="hidden" name="qualification_records" value={serialized}/>
 {rows.map((q,i)=><fieldset className="nw-qualification" key={q.id}><legend>Qualification {i+1}</legend><div className="nw-fields">
 {controlled?<>{academicFields.map(k=><AcademicSelect key={k} field={k} label={k==="institution"?"Institution":k==="qualification"?"Qualification":"Course or discipline"} value={q[k]} onChange={v=>update(q.id,k,v)}/>)}</>:<> <label className="nw-outlined-field"><span className="nw-field-caption">Institution</span><input required maxLength={200} value={q.institution} onChange={e=>update(q.id,"institution",e.target.value)}/></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Qualification</span><input required maxLength={150} value={q.qualification} onChange={e=>update(q.id,"qualification",e.target.value)}/></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Course or discipline</span><input required maxLength={150} value={q.discipline} onChange={e=>update(q.id,"discipline",e.target.value)}/></label>
</>}
 <label className="nw-outlined-field"><span className="nw-field-caption">Status</span><select value={q.status} onChange={e=>{update(q.id,"status",e.target.value);if(e.target.value==="in_progress")update(q.id,"award_year","")}}><option value="awarded">Awarded</option><option value="in_progress">In progress</option></select></label>
 {q.status==="awarded"&&<label className="nw-outlined-field"><span className="nw-field-caption">Year awarded</span>{controlled?<select required value={q.award_year} onChange={e=>update(q.id,"award_year",e.target.value)}><option value="">Select year</option>{Array.from({length:new Date().getFullYear()-1899},(_,i)=>String(new Date().getFullYear()-i)).map(y=><option key={y} value={y}>{y}</option>)}</select>:<input required type="number" min={1900} max={new Date().getFullYear()} step={1} value={q.award_year} onChange={e=>update(q.id,"award_year",e.target.value)}/>}</label>}
 </div><button type="button" className="nw-remove-qualification" onClick={()=>setRows(old=>old.filter(r=>r.id!==q.id))}>Remove qualification</button></fieldset>)}
 <button type="button" className="nw-add-qualification" disabled={rows.length>=30} onClick={()=>{setRows(old=>[...old,{...blank(),id:next}]);setNext(n=>n+1)}}>+ Add qualification</button>
 {rows.length===0&&<p>No qualification records entered. You may continue and return later.</p>}
 </>;
}
