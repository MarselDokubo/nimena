"use client";
import {PendingButton} from "@/components/pending-button";
import {useActionState} from "react";
import {enrollMFA,verifyMFA} from "./mfa-actions";
export function MFAPanel({factors}:{factors:{id:string}[]}){
 const [setup,enroll,settingUp]=useActionState(enrollMFA,{error:"",factorId:"",secret:"",qr:""});
 const [check,verify,checking]=useActionState(verifyMFA,{error:""});
 const factor=setup.factorId||factors[0]?.id;
 return <section className="nw-card" style={{maxWidth:760}}><h2>{factors.length?"Verify your identity":"Secure your staff account"}</h2><p>Use an authenticator app to access the protected membership records.</p>
 {!factor&&<form action={enroll}><PendingButton className="nw-primary" busy={settingUp} pendingLabel="Preparing…">Set up authenticator</PendingButton></form>}
 {setup.error&&<p role="alert">{setup.error}</p>}
 {setup.factorId&&<div><p>Scan this QR code with Google Authenticator or Microsoft Authenticator, or enter the setup key manually. Keep the key private.</p>{setup.qr&&<img src={setup.qr} alt="Private authenticator enrollment QR code" style={{width:180,height:180,background:"white",padding:8}}/>}<details><summary>Manual setup key</summary><code style={{overflowWrap:"anywhere"}}>{setup.secret}</code></details></div>}
 {factor&&<form action={verify}><input type="hidden" name="factor" value={factor}/><label className="nw-outlined-field"><span className="nw-field-caption">Six-digit verification code</span><input name="code" required inputMode="numeric" autoComplete="one-time-code" pattern="[0-9]{6}" maxLength={6}/></label><PendingButton className="nw-primary" busy={checking} pendingLabel="Verifying…">Verify and continue</PendingButton></form>}
 {check.error&&<p role="alert">{check.error}</p>}
 </section>;
}
