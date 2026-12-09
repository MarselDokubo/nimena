"use client";
import {v2Action} from "./v2-actions";
import {useFormStatus} from "react-dom";
function Submit(){const {pending}=useFormStatus();return <button type="submit" disabled={pending} className="nw-remove-qualification" style={{marginTop:0}}>{pending?"Deleting…":"Delete draft"}</button>;}
export function DiscardDraftButton({id,version}:{id:string;version:number}){return <form action={v2Action} onSubmit={e=>{if(!window.confirm("Delete this unsubmitted draft? It will be removed from your applications and cannot be resumed. A restricted test audit record is retained."))e.preventDefault();}}><input type="hidden" name="operation" value="discard"/><input type="hidden" name="case_id" value={id}/><input type="hidden" name="version" value={version}/><Submit/></form>;}
