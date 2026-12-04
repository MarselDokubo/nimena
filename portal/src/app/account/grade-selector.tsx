"use client";
import { useState } from "react";
import type { Grade,Route,Rule } from "@/lib/membership-policy";
export function GradeSelector({grades,routes,rules,initialGrade,initialRoute}:{grades:Grade[];routes:Route[];rules:Rule[];initialGrade?:string|null;initialRoute?:string|null}){
 const [grade,setGrade]=useState(initialGrade||"");
 const [route,setRoute]=useState(initialRoute||"");
 const choices=routes.filter(r=>r.grade_code===grade);
 const chosen=choices.find(r=>r.code===route);
 return <><div className="nw-fields"><label className="nw-outlined-field"><span className="nw-field-caption">Membership grade</span><select name="grade_code" required value={grade} onChange={e=>{setGrade(e.target.value);setRoute("");}}><option value="" aria-label="Select grade"></option>{grades.filter(g=>g.admission_mode==="application").map(g=><option key={g.code} value={g.code}>{g.name} ({g.designation})</option>)}</select></label><label className="nw-outlined-field"><span className="nw-field-caption">Preferred admission route</span><select name="route_code" required value={route} onChange={e=>setRoute(e.target.value)} disabled={!grade}><option value="" aria-label="Select route"></option>{choices.map(r=><option key={r.code} value={r.code}>{r.code} — {r.title}</option>)}</select></label></div>
 {chosen&&<section className="nw-policy-guidance"><h3>{chosen.title}</h3><p>Schedule 3, clause {chosen.clause}</p><p>{chosen.guidance}</p>{rules.filter(r=>r.grade_code===grade&&r.route_code===route).map(r=><p key={r.metric}><strong>{r.metric.replaceAll("_"," ")}:</strong> {r.comparison} {r.threshold} {r.unit}</p>)}<p>These are preliminary requirements, not an eligibility decision. Evidence and professional assessment are required.</p></section>}
 <p>Fellowship follows separate progression and Fellowship Requirements. Honorary Fellowship is by nomination, not ordinary application.</p></>;
}
