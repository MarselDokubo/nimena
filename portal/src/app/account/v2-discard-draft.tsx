"use client";
import {v2Action} from "./v2-actions";
import {PendingButton} from "@/components/pending-button";
function Submit(){return <PendingButton pendingLabel="Deleting…" className="nw-remove-qualification" style={{marginTop:0}}>Delete draft</PendingButton>;}
export function DiscardDraftButton({id,version}:{id:string;version:number}){return <form action={v2Action} onSubmit={e=>{if(!window.confirm("Delete this unsubmitted draft? It will be removed from your applications and cannot be resumed. A restricted test audit record is retained."))e.preventDefault();}}><input type="hidden" name="operation" value="discard"/><input type="hidden" name="case_id" value={id}/><input type="hidden" name="version" value={version}/><Submit/></form>;}
