"use client";
import {useState} from "react";
import type {Grade,Route,Rule} from "@/lib/membership-policy";
export function V2GradeSelector({grades,routes,rules,initialGrade="",initialRoute=""}:{grades:Grade[];routes:Route[];rules:Rule[];initialGrade?:string;initialRoute?:string}){
 const [grade,setGrade]=useState(initialGrade);
 const [route,setRoute]=useState(initialRoute);
 const choices=routes.filter(r=>r.grade_code===grade);
 const chosen=choices.find(r=>r.code===route);
 return <><div className="nw-fields" style={{rowGap:24,columnGap:20,marginTop:20,marginBottom:24}}>
 <label className="nw-outlined-field"><span className="nw-field-caption">Membership grade</span><select name="grade" required value={grade} onChange={e=>{setGrade(e.target.value);setRoute("");}}><option value="" aria-label="Select grade"></option>{grades.filter(g=>g.code!=="honorary").map(g=><option key={g.code} value={g.code}>{g.name} ({g.designation})</option>)}</select></label>
 <label className="nw-outlined-field"><span className="nw-field-caption">Admission route</span><select name="route" required disabled={!grade} value={route} onChange={e=>setRoute(e.target.value)}><option value="" aria-label="Select route"></option>{choices.map(r=><option key={r.code} value={r.code}>{r.code} — {r.title}</option>)}</select></label></div>
 {chosen&&<section className="nw-policy-guidance"><h3>{chosen.title}</h3><p>Schedule 3, clause {chosen.clause}</p><p>{chosen.guidance}</p>{rules.filter(r=>r.grade_code===grade&&r.route_code===route).map(r=><p key={r.metric}>{r.metric.replaceAll("_"," ")}: {r.comparison} {r.threshold} {r.unit}</p>)}</section>}</>;
}
