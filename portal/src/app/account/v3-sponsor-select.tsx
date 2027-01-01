"use client";
import {useState} from "react";
export function SponsorSelect({options}:{options:{id:string;name:string;number:string;grade:string}[]}){
 const [query,setQuery]=useState(""),[selected,setSelected]=useState("");
 const matches=options.filter(s=>s.id===selected||(s.name+" "+s.number).toLowerCase().includes(query.trim().toLowerCase()));
 return <div className="nw-fields"><label className="nw-outlined-field"><span className="nw-field-caption">Search eligible members</span><input value={query} onChange={e=>setQuery(e.target.value)} placeholder="Name or membership number"/></label><label className="nw-outlined-field"><span className="nw-field-caption">Eligible sponsor</span><select required name="person_id" value={selected} onChange={e=>setSelected(e.target.value)}><option value="">Select sponsor</option>{matches.map(s=><option key={s.id} value={s.id}>{s.name} · {s.number}</option>)}</select></label></div>;
}
