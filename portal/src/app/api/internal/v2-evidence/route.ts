import {cookies} from "next/headers";
import {authConfig,currentAccount,sessionCookie} from "@/lib/account-session";
import {demoEvidence} from "@/lib/v2-demo-evidence";
import {workflowRequest} from "@/lib/application-workflow";
export const runtime="nodejs";
export const dynamic="force-dynamic";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const secureHeaders={"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff","Content-Security-Policy":"default-src 'none'; sandbox","Referrer-Policy":"no-referrer"};
export async function GET(request:Request){
 const account=await currentAccount(),config=authConfig(),token=(await cookies()).get(sessionCookie)?.value;
 const fail=(status:number)=>new Response("Document unavailable",{status,headers:secureHeaders});
 if(process.env.NIMENA_V2_ENABLED!=="true"||account?.aal!=="aal2"||!config||!token)return fail(403);
 const params=new URL(request.url).searchParams,id=params.get("case")||"",evidence=params.get("evidence")||"",office=params.get("office")||"",version=Number(params.get("version"));
 if(!uuid.test(id)||!uuid.test(evidence)||!Number.isSafeInteger(version)||version<1||!["secretariat","committee","committee_chair","board","board_chair","national_chair","council","council_chair","sponsor"].includes(office))return fail(400);
 try{
 if(office!=="sponsor"){
 const fixture=await workflowRequest("rpc/v2_demo_evidence_category",{p_case:id,p_version:version,p_office:office,p_evidence:evidence});
 if(fixture?.ok){const category=await fixture.json();if(typeof category==="string"&&category){const doc=demoEvidence(category),inline=category==="passport"&&params.get("preview")==="1";return new Response(new Uint8Array(doc.bytes).buffer,{headers:{...secureHeaders,"Content-Type":doc.mime,"Content-Disposition":(inline?"inline":"attachment")+'; filename="NIMENA-SYSTEM-DEMO.'+doc.extension+'"'}});}}
 }
 const permission=await workflowRequest(office==="sponsor"?"rpc/v2_sponsor_evidence_path":"rpc/v2_review_evidence_path",office==="sponsor"?{p_case:id,p_version:version,p_evidence:evidence}:{p_case:id,p_version:version,p_office:office,p_evidence:evidence});
 if(!permission?.ok)return fail(403);
 const path=await permission.json();
 if(typeof path!=="string"||! /^[0-9a-f-]{36}\/[0-9a-f-]{36}\/[a-z_]+\/[0-9a-f-]{36}_[A-Za-z0-9_-]{1,90}\.(jpg|png|pdf)$/.test(path)||path.split("/")[1]!==id)return fail(404);
 const r=await fetch(config.url+"/storage/v1/object/authenticated/nimena-v2-evidence/"+path.split("/").map(encodeURIComponent).join("/"),{headers:{apikey:config.key,Authorization:"Bearer "+token},cache:"no-store",signal:AbortSignal.timeout(12000)});
 if(!r.ok)return fail(404);
 const bytes=await r.arrayBuffer();if(bytes.byteLength>3145728||!bytes.byteLength)return fail(413);
 const name=path.split("/").pop()!.slice(37),passport=path.split("/")[2]==="passport",jpg=name.endsWith(".jpg"),png=name.endsWith(".png");
 const signature=jpg?[255,216,255]:png?[137,80,78,71,13,10,26,10]:[37,80,68,70,45];
 if(!signature.every((v,i)=>new Uint8Array(bytes)[i]===v))return fail(415);
 const inline=passport&&(jpg||png)&&params.get("preview")==="1";
 return new Response(bytes,{headers:{...secureHeaders,"Content-Type":inline?(jpg?"image/jpeg":"image/png"):"application/octet-stream","Content-Disposition":(inline?"inline":"attachment")+'; filename="'+name+'"'}});
 }catch{return fail(503);}
}
