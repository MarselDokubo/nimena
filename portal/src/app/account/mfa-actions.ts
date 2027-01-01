"use server";
import {cookies} from "next/headers";
import {redirect} from "next/navigation";
import {authConfig,currentAccount,sessionCookie} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
const staffRoles=["membership_officer","committee_reviewer","council_approver","finance_officer","system_admin","member"];
const institutionalOffices=new Set(["secretariat","committee","committee_chair","board","board_chair","national_chair","council","council_chair","finance","auditor"]);
// The dashboard RPC derives current appointments from the verified caller and
// enabled preview access. It never accepts a caller-supplied role or user ID.
async function mfaAuthorization(account:NonNullable<Awaited<ReturnType<typeof currentAccount>>>):Promise<{allowed:boolean;office?:string;member?:boolean}>{
 if(process.env.VERCEL_ENV==="preview"&&process.env.NIMENA_V3_ISOLATED==="true")return {allowed:account.roles.some(r=>r==="v3_reviewer"||r==="v3_benefactor"||r==="v3_sponsor"||r==="v3_officer"||r==="v3_nominator"||r==="v3_admin"||r==="v3_auditor")};
 const legacy=account.roles.some(r=>staffRoles.includes(r));
 if(process.env.NIMENA_V2_ENABLED!=="true")return {allowed:legacy};
 const response=await workflowRequest("rpc/v2_dashboard",{});
 if(!response?.ok)return {allowed:legacy};
 const data=await response.json().catch(()=>null);
 const offices=Array.isArray(data?.offices)?data.offices.filter((o:unknown):o is string=>typeof o==="string"&&institutionalOffices.has(o)):[];
 const activeMember=typeof data?.membership?.number==="string"&&data.membership.number.startsWith("TEST-V2-")&&typeof data.membership.case_id==="string";
 return {allowed:legacy||offices.length>0||activeMember,member:activeMember,office:offices.length===1?offices[0]:undefined};
}
async function authRequest(path:string,body:Record<string,unknown>){
 const config=authConfig(),token=(await cookies()).get(sessionCookie)?.value;
 if(!config||!token)return null;
 try{const r=await fetch(config.url+"/auth/v1/"+path,{method:"POST",headers:{apikey:config.key,Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",signal:AbortSignal.timeout(10000)});return r.ok?await r.json():null;}catch{return null;}
}
export type MFAState={error:string;factorId:string;secret:string;qr:string};
export async function enrollMFA(_prev:MFAState,_form:FormData):Promise<MFAState>{
 const account=await currentAccount();const empty={factorId:"",secret:"",qr:""};
 if(!account||!(await mfaAuthorization(account)).allowed||account.factors.length||account.aal==="aal2")return {...empty,error:"Enrollment is not available for this session."};
 const data=await authRequest("factors",{factor_type:"totp",issuer:"NIMENA",friendly_name:"NIMENA "+Date.now()});
 if(typeof data?.id!=="string"||typeof data?.totp?.secret!=="string")return {...empty,error:"Unable to enroll. Confirm TOTP enrollment is enabled in Supabase."};
 return {error:"",factorId:data.id,secret:data.totp.secret,qr:typeof data.totp.qr_code==="string"?"data:image/svg+xml;base64,"+Buffer.from(data.totp.qr_code).toString("base64"):""};
}
export async function verifyMFA(_prev:{error:string},form:FormData):Promise<{error:string}>{
 const account=await currentAccount();
 if(!account)return {error:"Authorized staff or member session required."};
 const authorization=await mfaAuthorization(account);
 if(!authorization.allowed)return {error:"Authorized staff or member session required."};
 const factor=String(form.get("factor")||""),code=String(form.get("code")||"").trim();
 if(!/^[0-9a-f-]{36}$/i.test(factor)||!/^\d{6}$/.test(code))return {error:"Enter the six-digit authenticator code."};
 const challenge=await authRequest("factors/"+factor+"/challenge",{});
 if(typeof challenge?.id!=="string")return {error:"Unable to start verification. Sign in again and retry."};
 const verified=await authRequest("factors/"+factor+"/verify",{challenge_id:challenge.id,code});
 if(typeof verified?.access_token!=="string")return {error:"Code not accepted. Use the latest code from your authenticator."};
 try{const claims=JSON.parse(Buffer.from(verified.access_token.split(".")[1],"base64url").toString("utf8"));if(claims.aal!=="aal2"||claims.sub!==account.id)return {error:"Verification did not establish a secure session."};}catch{return {error:"Invalid session response."};}
 const lifetime=Math.min(3600,Number(verified.expires_in)||0);if(lifetime<=0)return {error:"Invalid session expiry."};
 (await cookies()).set(sessionCookie,verified.access_token,{httpOnly:true,secure:true,sameSite:"lax",path:"/",maxAge:lifetime});
 redirect(authorization.office?"/account?workspace=v2&view=office-"+encodeURIComponent(authorization.office):authorization.member?"/account?workspace=v2&view=subscriptions":"/account");
}
