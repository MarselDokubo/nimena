import {cookies} from "next/headers";
import {authConfig,currentAccount,sessionCookie} from "@/lib/account-session";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
export const runtime="nodejs";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const denied=()=>new Response("Document unavailable",{status:404,headers:{"Cache-Control":"no-store"}});
export async function GET(req:Request){
 if(!revisedEnabled())return denied();
 const query=new URL(req.url).searchParams,id=query.get("case_id")||"",eid=query.get("evidence_id")||"";
 if(!uuid.test(id)||!uuid.test(eid))return denied();
 const account=await currentAccount(),config=authConfig(),token=(await cookies()).get(sessionCookie)?.value;
 if(!account?.roles.includes("v3_reviewer")||account.aal!=="aal2"||!config||!token)return denied();
 try{
  const d=await revisedRequest("detail",{case_id:id});
  if(!d?.assigned||d.correction_active||d.case?.state!=="test_ready"||d.case.owner_id===account.id)return denied();
  const e=Array.isArray(d.evidence)?d.evidence.find((x:{id:string;case_revision:number})=>x.id===eid&&x.case_revision===d.case.revision):null;
  const path=e?.metadata?.storage_path;
  if(e?.metadata?.scan_state!=="clean"||typeof path!=="string")return denied();
  const parts=path.split("/");
  if(parts.length!==4||parts[0]!==d.case.owner_id||parts[1]!==id||!/^[a-z][a-z0-9_]{0,79}$/.test(parts[2])||!/^[0-9a-f-]{36}_[A-Za-z0-9_-]{1,90}\.(pdf|jpg|png)$/.test(parts[3]))return denied();
  const r=await fetch(config.url+"/storage/v1/object/authenticated/nimena-v3-evidence/"+parts.map(encodeURIComponent).join("/"),{headers:{apikey:config.key,Authorization:"Bearer "+token},cache:"no-store",redirect:"error",signal:AbortSignal.timeout(10000)});
  if(!r.ok)return denied();const bytes=await r.arrayBuffer();
  if(!bytes.byteLength||bytes.byteLength>3145728)return denied();
  return new Response(bytes,{headers:{"Content-Type":"application/octet-stream","Content-Disposition":'attachment; filename="'+parts[3].slice(37)+'"',"Cache-Control":"no-store","X-Content-Type-Options":"nosniff","Referrer-Policy":"no-referrer"}});
 }catch{return denied();}
}
