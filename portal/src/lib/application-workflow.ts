import {cookies} from "next/headers";
import {authConfig,sessionCookie} from "@/lib/account-session";
export async function workflowRequest(path:string,body?:Record<string,unknown>){
 const config=authConfig(),token=(await cookies()).get(sessionCookie)?.value;
 if(!config||!token)return null;
 try{return await fetch(config.url+"/rest/v1/"+path,{headers:{apikey:config.key,Authorization:"Bearer "+token,"Content-Type":"application/json"},method:body?"POST":"GET",body:body?JSON.stringify(body):undefined,cache:"no-store",signal:AbortSignal.timeout(10000)});}catch{return null}
}
export type Submission={id:string;reference:string;status:string;submitted_at:string;signature_name:string};
export async function ownSubmission(id:string):Promise<Submission|null|undefined>{
 const res=await workflowRequest("membership_applications?select=id,reference,status,submitted_at,signature_name&applicant_id=eq."+encodeURIComponent(id));
 if(!res?.ok)return undefined;
 const rows=await res.json();return Array.isArray(rows)?rows[0]||null:undefined;
}
