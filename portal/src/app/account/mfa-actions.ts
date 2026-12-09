"use server";
import {cookies} from "next/headers";
import {redirect} from "next/navigation";
import {authConfig,currentAccount,sessionCookie} from "@/lib/account-session";
const staffRoles=["membership_officer","committee_reviewer","council_approver","finance_officer","system_admin","member"];
async function authRequest(path:string,body:Record<string,unknown>){
 const config=authConfig(),token=(await cookies()).get(sessionCookie)?.value;
 if(!config||!token)return null;
 try{const r=await fetch(config.url+"/auth/v1/"+path,{method:"POST",headers:{apikey:config.key,Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",signal:AbortSignal.timeout(10000)});return r.ok?await r.json():null;}catch{return null;}
}
export type MFAState={error:string;factorId:string;secret:string;qr:string};
export async function enrollMFA(_prev:MFAState,_form:FormData):Promise<MFAState>{
 const account=await currentAccount();const empty={factorId:"",secret:"",qr:""};
 if(!account||!account.roles.some(r=>staffRoles.includes(r))||account.factors.length||account.aal==="aal2")return {...empty,error:"Enrollment is not available for this session."};
 const data=await authRequest("factors",{factor_type:"totp",issuer:"NIMENA",friendly_name:"NIMENA "+Date.now()});
 if(typeof data?.id!=="string"||typeof data?.totp?.secret!=="string")return {...empty,error:"Unable to enroll. Confirm TOTP enrollment is enabled in Supabase."};
 return {error:"",factorId:data.id,secret:data.totp.secret,qr:typeof data.totp.qr_code==="string"?"data:image/svg+xml;base64,"+Buffer.from(data.totp.qr_code).toString("base64"):""};
}
export async function verifyMFA(_prev:{error:string},form:FormData):Promise<{error:string}>{
 const account=await currentAccount();
 if(!account||!account.roles.some(r=>staffRoles.includes(r)))return {error:"Authorized staff or member session required."};
 const factor=String(form.get("factor")||""),code=String(form.get("code")||"").trim();
 if(!/^[0-9a-f-]{36}$/i.test(factor)||!/^\d{6}$/.test(code))return {error:"Enter the six-digit authenticator code."};
 const challenge=await authRequest("factors/"+factor+"/challenge",{});
 if(typeof challenge?.id!=="string")return {error:"Unable to start verification. Sign in again and retry."};
 const verified=await authRequest("factors/"+factor+"/verify",{challenge_id:challenge.id,code});
 if(typeof verified?.access_token!=="string")return {error:"Code not accepted. Use the latest code from your authenticator."};
 try{const claims=JSON.parse(Buffer.from(verified.access_token.split(".")[1],"base64url").toString("utf8"));if(claims.aal!=="aal2"||claims.sub!==account.id)return {error:"Verification did not establish a secure session."};}catch{return {error:"Invalid session response."};}
 const lifetime=Math.min(3600,Number(verified.expires_in)||0);if(lifetime<=0)return {error:"Invalid session expiry."};
 (await cookies()).set(sessionCookie,verified.access_token,{httpOnly:true,secure:true,sameSite:"lax",path:"/",maxAge:lifetime});
 redirect("/account");
}
