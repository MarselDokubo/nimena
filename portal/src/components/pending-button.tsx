"use client";
import {useFormStatus} from "react-dom";
import type {ButtonHTMLAttributes,ReactNode} from "react";
export function PendingSpinner(){return <span aria-hidden="true" style={{display:"inline-flex",verticalAlign:"middle",marginInlineEnd:8,flexShrink:0}}><svg className="nw-pending-spinner" width="16" height="16" viewBox="0 0 24 24" fill="none"><circle cx="12" cy="12" r="9" stroke="currentColor" strokeOpacity=".28" strokeWidth="2.5"/><path d="M12 3a9 9 0 0 1 9 9" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round"/></svg><style>{`.nw-pending-spinner{animation:nw-pending-spin .8s linear infinite;}@keyframes nw-pending-spin{to{transform:rotate(360deg)}}@media(prefers-reduced-motion:reduce){.nw-pending-spinner{animation:none}}`}</style></span>;}
type Props=ButtonHTMLAttributes<HTMLButtonElement>&{pendingLabel:string;children:ReactNode;busy?:boolean};
export function PendingButton({pendingLabel,children,disabled,busy=false,type="submit",style,...props}:Props){
 const {pending}=useFormStatus();const working=pending||busy;
 return <button {...props} type={type} disabled={disabled||working} aria-busy={working} style={{...style,...(working?{cursor:"progress",opacity:.8}:{})}}>{working?<><PendingSpinner/><span role="status" aria-live="polite">{pendingLabel}</span></>:children}</button>;
}
