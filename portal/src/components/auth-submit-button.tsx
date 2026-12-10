"use client";
import {useFormStatus} from "react-dom";
import {Icon} from "@/components/icon";
export function AuthSubmitButton({label,pendingLabel,disabled=false}:{label:string;pendingLabel:string;disabled?:boolean}){
 const {pending}=useFormStatus();
 return <button type="submit" disabled={disabled||pending} aria-busy={pending} data-pending={pending?"true":undefined} style={pending?{cursor:"progress",opacity:0.85}:undefined}>
 <span role="status" aria-live="polite">{pending?pendingLabel:label}</span>
 {pending?<svg className="member-auth-spinner" aria-hidden="true" viewBox="0 0 24 24" fill="none" width="18" height="18"><circle cx="12" cy="12" r="9" stroke="currentColor" strokeOpacity=".3" strokeWidth="2.5"/><path d="M12 3a9 9 0 0 1 9 9" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round"/></svg>:<Icon name="arrow"/>}
 <style>{`.member-auth-spinner{animation:member-auth-spin .8s linear infinite;}@keyframes member-auth-spin{to{transform:rotate(360deg)}}@media(prefers-reduced-motion:reduce){.member-auth-spinner{animation:none;}}`}</style>
 </button>;
}
