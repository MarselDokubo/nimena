import "server-only";
import {authConfig} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
export function revisedEnabled(){
 const c=authConfig();
 if(process.env.VERCEL_ENV!=="preview"||process.env.NIMENA_V3_ISOLATED!=="true"||!c)return false;
 if(process.env.NIMENA_V3_SHARED_DB==="true")return c.url==="https://ofsnlymotwxncsedxdbg.supabase.co";
 try {const host=new URL(c.url).hostname;return host===process.env.NIMENA_V3_ISOLATED_DB_HOST&&host.endsWith(".supabase.co")&&host!=="ofsnlymotwxncsedxdbg.supabase.co";}catch{return false}
}
export async function revisedRequest(op:string,p:Record<string,unknown>={}){
 if(!revisedEnabled())return null;
 const r=await workflowRequest("rpc/v3_isolated_workspace",{op,p});if(!r?.ok)return null;
 return await r.json().catch(()=>null);
}
