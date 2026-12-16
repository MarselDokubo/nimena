import { cookies } from "next/headers";

export const sessionCookie = "__Host-nimena-session";

export function authConfig() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  if (!url || !key) return null;
  if (process.env.VERCEL_ENV === "preview" && process.env.NIMENA_V3_ISOLATED === "true") {
    if(process.env.NIMENA_V3_SHARED_DB==="true"){
      if(url!=="https://ofsnlymotwxncsedxdbg.supabase.co"||process.env.NIMENA_V2_ENABLED==="true"||process.env.NIMENA_V3_MAIL_ENABLED==="true"||["SUPABASE_SECRET_KEY","PAYSTACK_SECRET_KEY","RESEND_API_KEY","NIMENA_V3_SERVICE_KEY","NIMENA_V3_RESEND_KEY","NIMENA_MAIL_SCHEDULER_SECRET"].some(k=>!!process.env[k]))return null;
      return {url,key};
    }
    const host=process.env.NIMENA_V3_ISOLATED_DB_HOST;
    if (!host || !/^[a-z0-9]+\.supabase\.co$/.test(host) || host==="ofsnlymotwxncsedxdbg.supabase.co" || url!=="https://"+host) return null;
    return {url,key};
  }
  if (url !== "https://ofsnlymotwxncsedxdbg.supabase.co") return null;
  return { url, key };
}

export async function currentAccount() {
  const config = authConfig();
  const token = (await cookies()).get(sessionCookie)?.value;
  if (!config || !token) return null;
  const headers = { apikey: config.key, Authorization: "Bearer " + token };
  try {
    const response = await fetch(config.url + "/auth/v1/user", { headers, cache: "no-store", signal: AbortSignal.timeout(8000) });
    if (!response.ok) return null;
    const user = await response.json();
    if (typeof user.id !== "string" || !user.email_confirmed_at || user.is_anonymous) return null;
    let roles:string[];
    if(process.env.VERCEL_ENV==="preview"&&process.env.NIMENA_V3_ISOLATED==="true"){
      const result=await fetch(config.url+"/rest/v1/rpc/v3_isolated_workspace",{headers:{...headers,"Content-Type":"application/json"},method:"POST",body:JSON.stringify({op:"catalog",p:{}}),cache:"no-store",signal:AbortSignal.timeout(8000)});
      if(!result.ok)return null;
      const data=await result.json();if(!["applicant","nominator","reviewer","benefactor","sponsor","officer","admin","auditor"].includes(data?.role))return null;
      roles=["v3_"+data.role];
    }else{
    const query = new URLSearchParams({ select: "role", user_id: "eq." + user.id, revoked_at: "is.null" });
    const rolesResponse = await fetch(config.url + "/rest/v1/user_roles?" + query, { headers, cache: "no-store", signal: AbortSignal.timeout(8000) });
    if (!rolesResponse.ok) return null;
    const rows = await rolesResponse.json();
    if (!Array.isArray(rows) || rows.length === 0) return null;
    roles = rows.map((row: { role: string }) => row.role);
    }
    const claims=JSON.parse(Buffer.from(token.split(".")[1],"base64url").toString("utf8"));
    const factors=Array.isArray(user.factors)?user.factors.filter((f: {id?:string;factor_type?:string;status?:string})=>f.factor_type==="totp"&&f.status==="verified"&&typeof f.id==="string").map((f:{id:string})=>({id:f.id})):[];
    return { aal: claims.aal==="aal2"?"aal2":"aal1", factors: factors as {id:string}[], id: user.id as string, email: typeof user.email === "string" ? user.email : "", roles };
  } catch {
    return null;
  }
}
