"use client";
import {useEffect,useId,useRef,useState} from "react";
import {academicSearch,canonicalAcademicValue} from "@/lib/academic-catalog";
import type {AcademicField} from "@/lib/academic-catalog";
const OTHER="__not_listed__";
export function AcademicSelect({field,label,value,onChange}:{field:AcademicField;label:string;value:string;onChange:(v:string)=>void}){
 const id=useId(),input=useRef<HTMLInputElement>(null),root=useRef<HTMLDivElement>(null),list=useRef<HTMLDivElement>(null);
 const [other,setOther]=useState(()=>!!value&&!canonicalAcademicValue(field,value));
 const [query,setQuery]=useState("");
 const [editing,setEditing]=useState(false);
 const [open,setOpen]=useState(false);
 const [active,setActive]=useState(-1);
 const canonical=canonicalAcademicValue(field,value);
 const choices=academicSearch(field,editing?query:"").map(o=>({value:o.value,label:o.value}));
 choices.push({value:OTHER,label:"Not listed — request review"});
 const displayed=other?value:editing?query:canonical||"";
 const valid=other?!!value.trim():!!canonical&&!editing;
 useEffect(()=>{input.current?.setCustomValidity(displayed.trim()&&!valid?"Select an option from the list, or choose Not listed to request review.":"");},[displayed,valid]);
 useEffect(()=>{if(open&&active>=0)list.current?.querySelector<HTMLElement>('[data-option-index="'+active+'"]')?.scrollIntoView({block:"nearest"});},[open,active]);
 useEffect(()=>{if(!open)return;function outside(e:PointerEvent){if(!root.current?.contains(e.target as Node)){setOpen(false);setActive(-1);}}document.addEventListener("pointerdown",outside);return()=>document.removeEventListener("pointerdown",outside);},[open]);
 function show(){if(other)return;setOpen(true);setActive(-1);}
 function pick(v:string){
 if(v===OTHER){setOther(true);onChange(editing&&!canonical?query.trim():"");}
 else{setOther(false);onChange(v);}
 setEditing(false);setQuery("");setOpen(false);setActive(-1);input.current?.setCustomValidity("");input.current?.focus();
 }
 function reset(){setOther(false);onChange("");setQuery("");setEditing(false);setOpen(true);setActive(-1);input.current?.focus();}
 return <div ref={root} className="nw-academic-combobox" style={{position:"relative",minWidth:0,alignSelf:"start"}} onBlur={e=>{if(!e.currentTarget.contains(e.relatedTarget as Node|null)){setOpen(false);setActive(-1);if(editing&&!query.trim()){setEditing(false);setQuery("");}}}}>
 <div style={{position:"relative",display:"grid",marginTop:9}}>
 <label className="nw-outlined-field" htmlFor={id} style={{marginTop:0}}><span className="nw-field-caption">{label}</span>
 <input ref={input} id={id} type="text" role={other?undefined:"combobox"} aria-expanded={other?undefined:open} aria-controls={other?undefined:id+"-options"} aria-autocomplete={other?undefined:"list"} aria-activedescendant={open&&active>=0?id+"-option-"+active:undefined} autoComplete="off" required maxLength={field==="institution"?200:150} value={displayed} placeholder={other?"Enter exact name":"Search or select"} style={{paddingRight:44}} onFocus={show} onClick={show} onChange={e=>{
 if(other){onChange(e.target.value);return;}
 setQuery(e.target.value);setEditing(true);onChange("");setOpen(true);setActive(-1);
 e.target.setCustomValidity(e.target.value.trim()?"Select an option from the list, or choose Not listed to request review.":"");
 }} onKeyDown={e=>{
 if(other)return;
 if(e.key==="ArrowDown"||e.key==="ArrowUp"){e.preventDefault();setOpen(true);setActive(i=>e.key==="ArrowDown"?Math.min(i+1,choices.length-1):i<0?choices.length-1:Math.max(i-1,0));}
 else if(e.key==="Enter"&&open){e.preventDefault();if(active>=0&&choices[active])pick(choices[active].value);else if(choices.length===2)pick(choices[0].value);}
 else if(e.key==="Escape"&&open){e.preventDefault();setOpen(false);setActive(-1);}
 else if(e.key==="Tab"){setOpen(false);setActive(-1);}
 }}/>
 </label>
 <button type="button" aria-label={other?"Choose "+label.toLowerCase()+" from list":(open?"Close ":"Open ")+label.toLowerCase()+" options"} aria-expanded={other?undefined:open} onMouseDown={e=>e.preventDefault()} onClick={()=>{if(other){reset();return;}if(open){setOpen(false);setActive(-1);}else{show();input.current?.focus();}}} style={{position:"absolute",right:6,top:"50%",transform:"translateY(-50%)",width:36,height:44,display:"grid",placeItems:"center",border:0,background:"transparent",color:"#153650",cursor:"pointer",padding:0}}>
 <svg aria-hidden="true" width="16" height="16" viewBox="0 0 16 16" fill="none"><path d={open&&!other?"M4 10l4-4 4 4":"M4 6l4 4 4-4"} stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round"/></svg>
 </button>
 </div>
 {open&&!other&&<div ref={list} id={id+"-options"} role="listbox" aria-label={label+" options"} style={{position:"absolute",zIndex:60,top:"calc(100% + 4px)",left:0,right:0,maxHeight:250,overflowY:"auto",background:"#fff",border:"1px solid #c5d3df",borderRadius:5,boxShadow:"0 5px 16px rgba(12,41,77,.13)"}}>
 {choices.length===1&&<div style={{padding:"10px 12px",color:"#607487",fontSize:14}}>No matching entries.</div>}
 {choices.map((o,i)=><div id={id+"-option-"+i} data-option-index={i} role="option" aria-selected={o.value===canonical} key={o.value} onPointerDown={e=>e.preventDefault()} onClick={()=>pick(o.value)} onMouseEnter={()=>setActive(i)} style={{padding:"11px 13px",cursor:"pointer",fontSize:16,lineHeight:1.4,background:active===i?"#e7eff6":"#fff",color:o.value===OTHER?"#526575":"#153650",borderTop:o.value===OTHER?"1px solid #dce5eb":undefined}}>{o.label}</div>)}
 </div>}
 {other&&<small style={{display:"block",marginTop:8}}>Unlisted entry — subject to review. Use the arrow to return to the catalogue.</small>}
 </div>;
}
