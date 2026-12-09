"use client";
import {useState} from "react";
import {academicSearch,canonicalAcademicValue} from "@/lib/academic-catalog";
import type {AcademicField} from "@/lib/academic-catalog";
const OTHER="__not_listed__";
export function AcademicSelect({field,label,value,onChange}:{field:AcademicField;label:string;value:string;onChange:(v:string)=>void}){
 const [search,setSearch]=useState("");
 const [other,setOther]=useState(()=>!!value&&!canonicalAcademicValue(field,value));
 const canonical=canonicalAcademicValue(field,value);
 const filtered=academicSearch(field,search);
 const choices=canonical&&!filtered.some(o=>o.value===canonical)?[{value:canonical},...filtered]:filtered;
 return <div style={{minWidth:0,display:"grid",gap:10}}>
 <label className="nw-outlined-field"><span className="nw-field-caption">{label}</span><select required value={other?OTHER:canonical||""} onChange={e=>{const v=e.target.value;setOther(v===OTHER);onChange(v===OTHER?"":v);setSearch("");}}><option value="">Select {label.toLowerCase()}</option>{choices.map(o=><option key={o.value} value={o.value}>{o.value}</option>)}<option value={OTHER}>Not listed — request review</option></select></label>
 {!other&&<input type="search" aria-label={"Filter "+label.toLowerCase()+" options"} placeholder={"Search "+label.toLowerCase()} value={search} onChange={e=>setSearch(e.target.value)} style={{marginTop:0,minHeight:36,fontSize:14}}/>}
 {other&&<><label className="nw-outlined-field"><span className="nw-field-caption">Exact {label.toLowerCase()} as recorded</span><input required maxLength={field==="institution"?200:150} value={value} onChange={e=>onChange(e.target.value)}/></label><small>This entry is not in the standard list and will require review.</small></>}
 </div>;
}
