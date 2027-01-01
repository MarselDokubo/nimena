"use client";
import {useEffect,useState} from "react";
import {startInvitedAccount} from "@/app/registration-actions";
import {AuthSubmitButton} from "@/components/auth-submit-button";
export function InviteForm({privacy,error}:{privacy:string;error:boolean}){
 const [token,setToken]=useState("");
 useEffect(()=>{const h=location.hash.slice(1);if(/^[a-f0-9]{64}$/.test(h)){setToken(h);history.replaceState(null,"","/auth/invite");}},[]);
 return <>{error&&<p role="alert">We could not activate your account. Check that you are using the invited email address, enter matching passwords, and reopen the original invitation if necessary.</p>}{!token?<p>Open the activation link issued by the administrator.</p>:<form className="member-login" action={startInvitedAccount}><input type="hidden" name="invite" value={token}/><label htmlFor="email">Invited email address</label><input id="email" name="email" type="email" required maxLength={254} autoComplete="email"/><label htmlFor="password">Choose your password</label><input id="password" name="password" type="password" required minLength={12} maxLength={128} autoComplete="new-password"/><label htmlFor="confirm">Confirm password</label><input id="confirm" name="confirm_password" type="password" required minLength={12} maxLength={128} autoComplete="new-password"/><label className="member-consent"><input type="checkbox" name="privacy" required/><span>I have read the <a href={privacy} target="_blank" rel="noreferrer">privacy notice</a> and understand that only sample supporting documents may be used during this evaluation.</span></label><AuthSubmitButton label="Activate account" pendingLabel="Creating secure account…"/></form>}</>;
}
