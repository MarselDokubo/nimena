"use client";
import {PendingButton} from "@/components/pending-button";
import {useActionState} from "react";
import {requestAcknowledgement} from "./submission-actions";
export function AcknowledgementButton(){
 const [state,action,pending]=useActionState(requestAcknowledgement,{message:"",accepted:false});
 return <form action={action}><PendingButton className="nw-secondary" busy={pending} disabled={state.accepted} pendingLabel="Requesting acknowledgement…">{state.accepted?"Acknowledgement requested":"Request email acknowledgement"}</PendingButton>{state.message&&<p role="status">{state.message}</p>}</form>;
}
