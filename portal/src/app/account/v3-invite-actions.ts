"use server";
import {randomBytes,createHash} from "node:crypto";
import {cookies} from "next/headers";
import {currentAccount,sessionCookie} from "@/lib/account-session";
import {revisedRequest} from "@/lib/v3-isolated";
import {inviteConfig} from "@/lib/v2-auth-config";
import {revalidatePath} from "next/cache";
import {redirect} from "next/navigation";
import {accountRoles,emailDomainSuggestion,roleLabel} from "./v3-account-roles";
export type InviteResult={message:string;link?:string;ok?:boolean;sent?:boolean};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const root="/account?workspace=revised&view=admin&section=invitations";
async function authorised(){const a=await currentAccount();return a?.aal==="aal2"&&a.roles.includes("v3_admin");}
async function issue(op:string,p:Record<string,unknown>):Promise<InviteResult>{
 const cfg=inviteConfig();if(!cfg||!await authorised())return {message:"You cannot send an invitation right now. Sign in again and complete security verification."};
 const token=randomBytes(32).toString("hex"),hash=createHash("sha256").update(token).digest("hex");
 const r=await revisedRequest(op,{...p,token_hash:hash});
 if(r?.error==="existing_account")return {message:"This email already has an account ("+roleLabel(String(r.role||"existing account"),String(r.office||""))+"). Use Existing accounts to inspect it."};
 if(r?.error==="rate_limit")return {message:"Invitation limit reached. Try again later."};
 if(!r?.id)return {message:"We could not create the invitation. Check the recipient details and selected role, then try again."};
 const share=process.env.NIMENA_V3_INVITE_SHARE_TOKEN||"",link=cfg.origin+"/auth/invite"+(/^[A-Za-z0-9_-]{16,128}$/.test(share)?"?vercel-share="+encodeURIComponent(share):"")+"#"+token;let accepted=false;
 const auth=(await cookies()).get(sessionCookie)?.value;
 if(auth)try{const sent=await fetch("https://nimena-membership-portal.vercel.app/api/v3/account-invite-mail",{method:"POST",headers:{Authorization:"Bearer "+auth,"Content-Type":"application/json"},body:JSON.stringify({id:r.id,token}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(25000)});accepted=sent.ok&&(await sent.json()).state==="provider_accepted";}catch{}
 revalidatePath("/account");return {ok:true,sent:accepted,message:accepted?"Invitation sent successfully. You can track its status in Invitation History.":"Invitation created, but email delivery could not be confirmed. Copy the private activation link or resend from history.",link};
}
export async function issueInvite(_prev:InviteResult,form:FormData):Promise<InviteResult>{
 const email=String(form.get("email")||"").trim().toLowerCase(),role=accountRoles.find(x=>x.key===form.get("role")),authority=String(form.get("authority")||"").trim(),domain=emailDomainSuggestion(email);
 if(!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)||email.length>254||!role)return {message:"Enter a valid email and choose an account role."};
 if(domain)return {message:"Check the email domain. Did you mean "+email.split("@")[0]+"@"+domain+"?"};
 if(role.office&&(authority.length<3||authority.length>2000))return {message:"Enter an appointment or authorisation reference."};
 return issue("account_invite_create",{email,role:role.role,office:role.office,authority});
}
export async function resendInvite(_prev:InviteResult,form:FormData):Promise<InviteResult>{const id=String(form.get("id")||"");return uuid.test(id)?issue("account_invite_resend",{id}):{message:"Invitation unavailable."};}
export async function revokeInvite(form:FormData){const id=String(form.get("id")||"");if(await authorised()&&uuid.test(id))await revisedRequest("account_invite_revoke",{id});revalidatePath("/account");}
export async function disableInvitedAccount(form:FormData){const id=String(form.get("id")||""),reason=String(form.get("authority")||"").trim();if(await authorised()&&uuid.test(id)&&reason.length>=3&&reason.length<=2000)await revisedRequest("account_test_disable",{id,authority:reason});revalidatePath("/account");}
export async function changeAccountStatus(form:FormData){const id=String(form.get("user_id")||""),reason=String(form.get("authority")||"").trim(),enabled=String(form.get("enabled")||"");let ok=false;if(await authorised()&&uuid.test(id)&&reason.length>=3&&reason.length<=2000&&["true","false"].includes(enabled))ok=!!(await revisedRequest("account_status",{user_id:id,authority:reason,enabled:enabled==="true"}))?.id;redirect(root+"&result="+(ok?"admin_saved":"blocked"));}

export async function changeAccountRole(form:FormData){const id=String(form.get("user_id")||""),role=accountRoles.find(x=>x.key===form.get("role")),authority=String(form.get("authority")||"").trim();let ok=false;if(await authorised()&&uuid.test(id)&&role&&authority.length>=3&&authority.length<=2000)ok=!!(await revisedRequest("account_role_change",{user_id:id,role:role.role,office:role.office,authority}))?.id;redirect(root+"&result="+(ok?"admin_saved":"blocked"));}
