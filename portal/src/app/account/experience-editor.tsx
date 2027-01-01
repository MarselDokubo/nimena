"use client";
import {useState,useEffect} from "react";
export const practiceTypes = ["Shore-based","Seagoing","Offshore","Shipyard / dry dock","Internship / cadetship","Other"] as const;
export type Experience={employer:string;position:string;practice_type:string;start_date:string;end_date:string;current:boolean;responsibilities:string;projects:string};
const blank=():Experience=>({employer:"",position:"",practice_type:"",start_date:"",end_date:"",current:false,responsibilities:"",projects:""});
export function ExperienceEditor({initial,legacy,onRecordsChange}:{initial:Experience[];legacy:string;onRecordsChange?:(raw:string)=>void}){
 const [rows,setRows]=useState(()=>initial.length?initial.map((r,i)=>({...r,id:i})):onRecordsChange?[]:[{...blank(),id:0}]);
 const [next,setNext]=useState(rows.length);
 const change=(id:number,patch:Partial<Experience>)=>setRows(old=>old.map(r=>r.id===id?{...r,...patch}:r));
 const today=new Date().toISOString().slice(0,10);
 const serialized=JSON.stringify(rows.map(({id,...r})=>r));
 useEffect(()=>{onRecordsChange?.(serialized);},[serialized,onRecordsChange]);
 return <><p>Enter each employment or supervised training period separately. Include relevant technical responsibilities.</p>
 {legacy&&<details className="nw-policy-guidance"><summary>Previously saved experience notes</summary><p style={{whiteSpace:"pre-wrap"}}>{legacy}</p><p>Use these notes to complete your records. The original notes are retained.</p></details>}
 <input type="hidden" name="experience_records" value={serialized}/>
 {rows.map((r,i)=><fieldset className="nw-qualification" key={r.id}><legend>Experience {i+1}</legend><div className="nw-fields">
 <label className="nw-outlined-field"><span className="nw-field-caption">Employer or organisation</span><input required maxLength={200} value={r.employer} onChange={e=>change(r.id,{employer:e.target.value})}/></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Position or rank</span><input required maxLength={150} value={r.position} onChange={e=>change(r.id,{position:e.target.value})}/></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Type of practice</span><select required value={r.practice_type} onChange={e=>change(r.id,{practice_type:e.target.value})}><option value="" aria-label="Select type"></option>{practiceTypes.map(t=><option key={t}>{t}</option>)}</select></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Start date</span><input required type="date" min="1900-01-01" max={today} value={r.start_date} onChange={e=>change(r.id,{start_date:e.target.value})}/></label>
 {!r.current&&<label className="nw-outlined-field"><span className="nw-field-caption">End date</span><input required type="date" min={r.start_date||"1900-01-01"} max={today} value={r.end_date} onChange={e=>change(r.id,{end_date:e.target.value})}/></label>}
 <label style={{display:"flex",alignItems:"center",gap:10,alignSelf:"center"}}><input type="checkbox" style={{width:18,height:18,minHeight:0,margin:0}} checked={r.current} onChange={e=>change(r.id,{current:e.target.checked,...(e.target.checked?{end_date:""}:{})})}/> I currently work here</label>
 </div><label className="nw-outlined-field"><span className="nw-field-caption">Key responsibilities</span><textarea required rows={3} maxLength={1500} value={r.responsibilities} onChange={e=>change(r.id,{responsibilities:e.target.value})}/></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Relevant projects or achievements (optional)</span><textarea rows={3} maxLength={1000} value={r.projects} onChange={e=>change(r.id,{projects:e.target.value})}/></label>
 <button type="button" className="nw-remove-qualification" onClick={()=>setRows(old=>old.filter(x=>x.id!==r.id))}>Remove experience</button></fieldset>)}
 <button type="button" className="nw-add-qualification" disabled={rows.length>=30} onClick={()=>{setRows(old=>[...old,{...blank(),id:next}]);setNext(n=>n+1)}}>+ Add experience</button>
 {!rows.length&&<p>No experience records entered. You may continue and return later.</p>}
 </>;
}
