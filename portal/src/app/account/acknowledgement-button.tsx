"use client";
import {useActionState} from "react";
import {requestAcknowledgement} from "./submission-actions";
export function AcknowledgementButton(){
 const [state,action,pending]=useActionState(requestAcknowledgement,{message:"",accepted:false});
 return <form action={action}><button className="nw-secondary" disabled={pending||state.accepted}>{pending?"Requesting…":state.accepted?"Acknowledgement requested":"Request email acknowledgement"}</button>{state.message&&<p role="status">{state.message}</p>}</form>;
}
