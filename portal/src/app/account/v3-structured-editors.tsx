"use client";
import {useCallback,useState,useEffect} from "react";
import {QualificationEditor,type Qualification} from "./qualification-editor";
import {ExperienceEditor,type Experience} from "./experience-editor";
import {BackgroundEditor} from "./background-editor";
import {backgroundSchemas,type BackgroundKey,type RecordFields} from "@/lib/application-background";
import {applicableRecords,parseRecordRows,recordTitles,recordLabels,recordSchemas,fellowshipRecordKeys,type RecordKey} from "@/lib/v3-structured-records";
function FellowshipRecords({recordKey,raw,onRecordsChange}:{recordKey:RecordKey;raw:string|undefined;onRecordsChange:(raw:string)=>void}){
 const schema:Record<string,number>=recordSchemas[recordKey];
 const [rows,setRows]=useState(()=>parseRecordRows(raw).map((r,i)=>({id:i,record:Object.fromEntries(Object.keys(schema).map(k=>[k,typeof r[k]==="string"?r[k] as string:""]))})));
 const [next,setNext]=useState(rows.length);
 const serialized=JSON.stringify(rows.map(r=>r.record));
 useEffect(()=>{onRecordsChange(serialized);},[serialized,onRecordsChange]);
 return <><p>{recordKey==="publication_records"?"Enter each published work separately, with its full citation and verifiable supporting evidence.":recordKey==="agm_attendance_records"?"Enter distinct NIMENA AGM events and attendance evidence. Verified institutional records can be used instead of duplicate uploads.":"Record relevant institutional contributions, dates, role and evidence."}</p>{rows.map((row,i)=><fieldset className="nw-qualification" key={row.id}><legend>Record {i+1}</legend><div className="nw-fields">{Object.entries(schema).map(([k,max])=><label className="nw-outlined-field" key={k}><span className="nw-field-caption">{recordLabels[k]||k}</span>{max>=1000?<textarea rows={3} maxLength={max} value={row.record[k]||""} onChange={e=>setRows(old=>old.map(r=>r.id===row.id?{...r,record:{...r.record,[k]:e.target.value}}:r))}/>:<input type={k.endsWith("_date")?"date":"text"} maxLength={max} max={k.endsWith("_date")?new Date().toISOString().slice(0,10):undefined} value={row.record[k]||""} onChange={e=>setRows(old=>old.map(r=>r.id===row.id?{...r,record:{...r.record,[k]:e.target.value}}:r))}/>}</label>)}</div><button type="button" className="nw-remove-qualification" onClick={()=>setRows(old=>old.filter(r=>r.id!==row.id))}>Remove record</button></fieldset>)}<button type="button" className="nw-add-qualification" disabled={rows.length>=30} onClick={()=>{setRows(old=>[...old,{id:next,record:Object.fromEntries(Object.keys(schema).map(k=>[k,""]))}]);setNext(n=>n+1)}}>+ Add record</button></>;
}
function Editor({recordKey,raw,onChange}:{recordKey:RecordKey;raw:string|undefined;onChange:(key:RecordKey,raw:string)=>void}){
 const onRecordsChange=useCallback((value:string)=>onChange(recordKey,value),[onChange,recordKey]);
 const rows=parseRecordRows(raw);
 return <section className="nw-print-background"><h3>{recordTitles[recordKey]}</h3>
 {recordKey==="qualification_records"?<QualificationEditor initial={rows as Qualification[]} legacy="" controlled onRecordsChange={onRecordsChange}/>:recordKey==="experience_records"?<ExperienceEditor initial={rows as Experience[]} legacy="" onRecordsChange={onRecordsChange}/>:fellowshipRecordKeys.includes(recordKey)?<FellowshipRecords recordKey={recordKey} raw={raw} onRecordsChange={onRecordsChange}/>:<BackgroundEditor section={(Object.keys(backgroundSchemas) as BackgroundKey[]).find(k=>backgroundSchemas[k].column===recordKey)!} initial={rows as RecordFields[]} onRecordsChange={onRecordsChange}/>}</section>;
}
export function V3StructuredEditors({route,values,onChange}:{route:string;values:Record<string,string>;onChange:(key:RecordKey,raw:string)=>void}){
 return <><p>Use the original NIMENA record editors to enter each applicable qualification, employment period and professional credential. Add records individually. Claims remain subject to verification; sea-service dates do not establish verified qualifying months.</p>{route==="F1"&&<div className="nw-policy-guidance"><h3>Fellowship screening guidance</h3><p>The standard pathway normally requires ten consecutive Corporate years in good standing, fifteen relevant post-qualification years, at least five distinct recognised publications and five distinct NIMENA AGM attendances. These are declared records for Board of Fellows assessment, not verified eligibility. Transition pathways and special exceptions require recorded operative authority before activation.</p><p>Declared publications: {parseRecordRows(values.publication_records).length} · Declared AGM attendance records: {parseRecordRows(values.agm_attendance_records).length}</p></div>}{applicableRecords(route).map(key=><Editor key={key} recordKey={key} raw={values[key]} onChange={onChange}/>)}</>;
}
