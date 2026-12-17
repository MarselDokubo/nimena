import {AuthSubmitButton} from "@/components/auth-submit-button";
import {cookies} from "next/headers";
import {MemberAccessLayout} from "@/components/member-access-layout";
import {Icon} from "@/components/icon";
import {startAuthEmail,finishRecovery} from "@/app/registration-actions";
import {authEmailEnabled,registrationConfig,recoveryCookie} from "@/lib/v2-auth-config";
export const dynamic="force-dynamic";
export default async function AuthAccess({searchParams}:{searchParams:Promise<{mode?:string;sent?:string;error?:string}>}){
 const p=await searchParams,registration=registrationConfig(),mode=p.mode==="signup"?"signup":p.mode==="reset"?"reset":"recovery",enabled=authEmailEnabled()&&(mode!=="signup"||!!registration)&&(mode!=="reset"||!!(await cookies()).get(recoveryCookie)?.value);
 return <MemberAccessLayout>
 <a className="member-entry__back" href="/">← Back to sign in</a>
 <h2 id="member-access">{mode==="signup"?"Create your account":mode==="reset"?"Choose a new password":"Recover your account"}</h2>
 <p className="member-entry__lead">{mode==="signup"?"Start your NIMENA membership journey.":mode==="reset"?"Choose a secure password for your account.":"Enter your email to receive a secure recovery link."}</p>
 {!enabled?<p role="status">This service is temporarily unavailable. Contact the Membership Secretariat for assistance.</p>:p.sent?<p role="status">If your request is eligible, a secure link will be sent to your email. Open it in this browser and check your spam folder if needed. Contact the Secretariat if you need help.</p>:<form className="member-login" action={mode==="reset"?finishRecovery:startAuthEmail}>
 <input type="hidden" name="mode" value={mode} style={{display:"none"}}/>
 {mode!=="reset"&&<><label htmlFor="access-email">Email address</label><input id="access-email" name="email" type="email" placeholder="Enter your email address" autoComplete="email" required maxLength={254}/></>}
 {mode!=="recovery"&&<><label htmlFor="access-password">New password</label><input id="access-password" type="password" name="password" placeholder="Create a password" autoComplete="new-password" required minLength={12} maxLength={128}/><label htmlFor="access-confirm">Confirm password</label><input id="access-confirm" type="password" name="confirm_password" placeholder="Re-enter your password" autoComplete="new-password" required minLength={12} maxLength={128}/><p className="member-entry__hint">Use at least 12 characters. A unique passphrase is recommended.</p></>}
 {mode==="signup"&&registration&&<label className="member-consent"><input type="checkbox" name="privacy" required/><span>I have read the <a href={registration.url} target="_blank" rel="noreferrer">privacy notice</a> and agree to use an email address I control and sample supporting information for this evaluation.</span></label>}
 {p.error&&<p role="alert" style={{color:"#a32d2d",fontSize:".9rem"}}>We could not complete your request. Check your email and password details, or request a new link if the previous one expired.</p>}
 <AuthSubmitButton label={mode==="signup"?"Create account":mode==="reset"?"Update password":"Send recovery email"} pendingLabel={mode==="signup"?"Creating your account…":mode==="reset"?"Updating password…":"Sending recovery email…"}/>
 </form>}
 <div className="member-entry__apply"><span>{mode==="signup"?"Already have an account?":"Remember your password?"}</span><a href="/">Sign in <Icon name="arrow"/></a></div>
 {mode!=="signup"&&registration&&<p className="member-login__verify"><a href="/auth/access?mode=signup">Create an account</a></p>}
 <p className="member-entry__environment">Evaluation access: use sample supporting documents and sandbox payments only.</p>
 <div className="member-entry__links"><a href="/membership">Membership information</a><a href="/privacy">Privacy notice</a><a href="https://nimena.org.ng/">Main website</a><a href="https://nimenajournals.com/">Research and journals</a></div>
 </MemberAccessLayout>;
}
