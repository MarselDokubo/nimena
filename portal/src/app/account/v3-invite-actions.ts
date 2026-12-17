"use server";
import {randomBytes,createHash} from "node:crypto";
import {currentAccount} from "@/lib/account-session";
import {revisedRequest} from "@/lib/v3-isolated";
import {inviteConfig} from "@/lib/v2-auth-config";
import {revalidatePath} from "next/cache";
export type InviteResult={message:string;link?:string};
export async function issueInvite(_prev:InviteResult,form:FormData):Promise<InviteResult>{
 const a=await currentAccount(),cfg=inviteConfig();if(!cfg||a?.aal!=="aal2"||!a.roles.includes("v3_admin"))return {message:"Invitation service or authority unavailable."};
 const token=randomBytes(32).toString("hex"),role=String(form.get("role")||""),office=String(form.get("office")||"");
 const r=await revisedRequest("account_invite_create",{email:String(form.get("email")||"").trim().toLowerCase(),role,office:["applicant","benefactor"].includes(role)?"":office,authority:String(form.get("authority")||""),token_hash:createHash("sha256").update(token).digest("hex")});
 if(!r?.id)return {message:"Invitation could not be issued. Check the role, email and authority. Existing accounts need separate review."};
 revalidatePath("/account");return {message:"Invitation created. Share the link privately with the named recipient. It is displayed once and expires in seven days.",link:cfg.origin+"/auth/invite#"+token};
}
export async function revokeInvite(form:FormData){
 const a=await currentAccount(),id=String(form.get("id")||"");if(a?.aal==="aal2"&&a.roles.includes("v3_admin")&&/^[0-9a-f-]{36}$/.test(id))await revisedRequest("account_invite_revoke",{id});revalidatePath("/account");
}

export async function disableInvitedAccount(form:FormData){const a=await currentAccount(),id=String(form.get("id")||""),reason=String(form.get("authority")||"").trim();if(a?.aal==="aal2"&&a.roles.includes("v3_admin")&&/^[0-9a-f-]{36}$/.test(id)&&reason.length>=3&&reason.length<=2000)await revisedRequest("account_test_disable",{id,authority:reason});revalidatePath("/account");}
