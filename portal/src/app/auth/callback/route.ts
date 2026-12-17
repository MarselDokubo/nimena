import {cookies} from "next/headers";
import {authConfig,sessionCookie} from "@/lib/account-session";
import {authEmailEnabled,authOrigin,registrationConfig,pkceCookie,recoveryCookie,secureAuthCookie} from "@/lib/v2-auth-config";
export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function GET(request:Request){
 const config=authConfig(),jar=await cookies(),flow=jar.get(pkceCookie)?.value||"",[mode,verifier,privacy]=flow.split(":");
 const code=new URL(request.url).searchParams.get("code")||"";
 const fail=()=>Response.redirect(authOrigin+"/auth/access?error=expired",303);
 jar.delete(pkceCookie);
 if(!authEmailEnabled()||!config||!["signup","recovery","invite"].includes(mode)||! /^[A-Za-z0-9_-]{64}$/.test(verifier||"")||! /^[A-Za-z0-9_-]{20,200}$/.test(code))return fail();
 try{
 const r=await fetch(config.url+"/auth/v1/token?grant_type=pkce",{method:"POST",headers:{apikey:config.key,"Content-Type":"application/json"},body:JSON.stringify({auth_code:code,code_verifier:verifier}),cache:"no-store",signal:AbortSignal.timeout(10000)});
 if(!r.ok)return fail();const x=await r.json();if(typeof x.access_token!=="string"||typeof x.user?.id!=="string"||!x.user.email_confirmed_at||x.user.is_anonymous)return fail();
 if(mode==="recovery"){
 const seconds=Math.min(600,Number(x.expires_in)||0);if(seconds<=0)return fail();
 jar.delete(sessionCookie);jar.set(recoveryCookie,x.access_token,{...secureAuthCookie,maxAge:seconds});
 return Response.redirect(authOrigin+"/auth/access?mode=reset",303);
 }
 const registration=registrationConfig(),secret=process.env.SUPABASE_SECRET_KEY;
 let enrolled=false;
 if(mode==="invite"&&process.env.VERCEL_ENV==="preview"&&process.env.NIMENA_V3_ISOLATED==="true"&&/^[a-f0-9]{64}$/.test(privacy)){
 const z=await fetch(config.url+"/rest/v1/rpc/v3_invite_claim",{method:"POST",headers:{apikey:config.key,Authorization:"Bearer "+x.access_token,"Content-Type":"application/json"},body:JSON.stringify({p_hash:privacy}),cache:"no-store",signal:AbortSignal.timeout(8000)});
 enrolled=z.ok&&(await z.json())===true;
 }else if(mode==="signup"&&registration&&registration.version===privacy&&process.env.VERCEL_ENV==="preview"&&process.env.NIMENA_V3_ISOLATED==="true"){
 const z=await fetch(config.url+"/rest/v1/rpc/v3_enroll_confirmed_signup",{method:"POST",headers:{apikey:config.key,Authorization:"Bearer "+x.access_token,"Content-Type":"application/json"},body:JSON.stringify({p_privacy_version:privacy}),cache:"no-store",signal:AbortSignal.timeout(8000)});enrolled=z.ok&&(await z.json())===true;
 }else if(mode==="signup"&&registration&&registration.version===privacy&&secret?.startsWith("sb_secret_")){
 const z=await fetch(config.url+"/rest/v1/rpc/v2_enroll_confirmed_test_signup",{method:"POST",headers:{apikey:secret,"Content-Type":"application/json"},body:JSON.stringify({p_user:x.user.id,p_privacy_version:privacy}),cache:"no-store",signal:AbortSignal.timeout(8000)});
 enrolled=z.ok&&(await z.json())===true;
 }
 await fetch(config.url+"/auth/v1/logout?scope=local",{method:"POST",headers:{apikey:config.key,Authorization:"Bearer "+x.access_token},cache:"no-store",signal:AbortSignal.timeout(5000)}).catch(()=>null);
 return Response.redirect(authOrigin+"/?notice="+(enrolled?"registration_confirmed":"registration_review"),303);
 }catch{return fail();}
}
