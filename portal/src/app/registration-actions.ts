"use server";
import {randomBytes,createHash} from "node:crypto";
import {cookies} from "next/headers";
import {redirect} from "next/navigation";
import {authConfig,sessionCookie} from "@/lib/account-session";
import {authEmailEnabled,authOrigin,registrationConfig,pkceCookie,recoveryCookie,secureAuthCookie} from "@/lib/v2-auth-config";
const emailPattern=/^[^\s@]+@[^\s@]+\.[^\s@]+$/;
function strongPassword(p:string){return p.length>=12&&p.length<=128;}
export async function startAuthEmail(form:FormData){
 const mode=String(form.get("mode")||""),email=String(form.get("email")||"").trim().toLowerCase(),password=String(form.get("password")||""),registration=registrationConfig(),config=authConfig();
 if(!config||!authEmailEnabled()||!["signup","recovery"].includes(mode))redirect("/auth/access?error=unavailable");
 if(!emailPattern.test(email)||email.length>254)redirect("/auth/access?mode="+mode+"&error=invalid");
 if(mode==="signup"&&(!registration||form.get("privacy")!=="on"||!strongPassword(password)||password!==String(form.get("confirm_password")||"")))redirect("/auth/access?mode=signup&error=invalid");
 const verifier=randomBytes(48).toString("base64url"),challenge=createHash("sha256").update(verifier).digest("base64url");
 const jar=await cookies();jar.set(pkceCookie,mode+":"+verifier+":"+(mode==="signup"?registration!.version:"none"),{...secureAuthCookie,maxAge:3600});
 const body:Record<string,unknown>={email,code_challenge:challenge,code_challenge_method:"s256"};if(mode==="signup")body.password=password;
 try{await fetch(config.url+"/auth/v1/"+(mode==="signup"?"signup":"recover")+"?redirect_to="+encodeURIComponent(authOrigin+"/auth/callback"),{method:"POST",headers:{apikey:config.key,"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",signal:AbortSignal.timeout(10000)});}catch{}
 // Identical response for unknown accounts and upstream rejection; do not disclose account existence.
 redirect("/auth/access?mode="+mode+"&sent=1");
}
export async function finishRecovery(form:FormData){
 const password=String(form.get("password")||""),confirm=String(form.get("confirm_password")||""),config=authConfig(),jar=await cookies(),token=jar.get(recoveryCookie)?.value;
 if(!authEmailEnabled()||!config||!token)redirect("/auth/access?mode=recovery&error=expired");
 if(!strongPassword(password)||password!==confirm)redirect("/auth/access?mode=reset&error=invalid");
 let success=false;
 try{
 const headers={apikey:config.key,Authorization:"Bearer "+token,"Content-Type":"application/json"};
 const r=await fetch(config.url+"/auth/v1/user",{method:"PUT",headers,body:JSON.stringify({password}),cache:"no-store",signal:AbortSignal.timeout(10000)});
 if(r.ok){success=true;await fetch(config.url+"/auth/v1/logout?scope=global",{method:"POST",headers,cache:"no-store",signal:AbortSignal.timeout(5000)}).catch(()=>null);}
 }catch{}
 if(!success)redirect("/auth/access?mode=reset&error=unavailable");
 jar.delete(recoveryCookie);jar.delete(pkceCookie);jar.delete(sessionCookie);
 redirect("/?notice=password_reset");
}
