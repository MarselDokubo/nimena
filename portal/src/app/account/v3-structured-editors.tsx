"use client";
import {useCallback} from "react";
import {QualificationEditor,type Qualification} from "./qualification-editor";
import {ExperienceEditor,type Experience} from "./experience-editor";
import {BackgroundEditor} from "./background-editor";
import {backgroundSchemas,type BackgroundKey,type RecordFields} from "@/lib/application-background";
import {applicableRecords,parseRecordRows,recordTitles,type RecordKey} from "@/lib/v3-structured-records";
function Editor({recordKey,raw,onChange}:{recordKey:RecordKey;raw:string|undefined;onChange:(key:RecordKey,raw:string)=>void}){
 const onRecordsChange=useCallback((value:string)=>onChange(recordKey,value),[onChange,recordKey]);
 const rows=parseRecordRows(raw);
 return <section className="nw-print-background"><h3>{recordTitles[recordKey]}</h3>
 {recordKey==="qualification_records"?<QualificationEditor initial={rows as Qualification[]} legacy="" controlled onRecordsChange={onRecordsChange}/>:recordKey==="experience_records"?<ExperienceEditor initial={rows as Experience[]} legacy="" onRecordsChange={onRecordsChange}/>:<BackgroundEditor section={(Object.keys(backgroundSchemas) as BackgroundKey[]).find(k=>backgroundSchemas[k].column===recordKey)!} initial={rows as RecordFields[]} onRecordsChange={onRecordsChange}/>}</section>;
}
export function V3StructuredEditors({route,values,onChange}:{route:string;values:Record<string,string>;onChange:(key:RecordKey,raw:string)=>void}){
 return <><p>Use the original NIMENA record editors to enter each applicable qualification, employment period and professional credential. Add records individually. Claims remain subject to verification; sea-service dates do not establish verified qualifying months.</p>{applicableRecords(route).map(key=><Editor key={key} recordKey={key} raw={values[key]} onChange={onChange}/>)}</>;
}
