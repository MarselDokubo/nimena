"use client";
import { useActionState } from "react";
import type { ReactNode } from "react";
import { saveDraft,saveQualifications,saveExperience,saveBackground } from "./draft-actions";

export function DraftForm({section,children}:{section:string;children:ReactNode}){
 const [state,action,pending]=useActionState(section==="experience"?saveExperience:section==="qualifications"?saveQualifications:saveBackground,{error:""});
 const qualification=section!=="grade";
 return <form className="nw-form" action={qualification?action:saveDraft} aria-busy={qualification&&pending}>
 {qualification&&state.error&&<p className="nw-notice" role="alert" style={{color:"#922f35",background:"#fff0f0",border:"1px solid #e3bfc1"}}>{state.error}</p>}
 <fieldset disabled={qualification&&pending} style={{border:0,padding:0,margin:0,minWidth:0}}>
 {children}
 </fieldset>
 {qualification&&pending&&<p role="status">Saving records…</p>}
 </form>;
}
