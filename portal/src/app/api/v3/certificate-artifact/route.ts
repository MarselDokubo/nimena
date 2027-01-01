import {currentAccount} from "@/lib/account-session";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
import {digest,verifyTestArtifact} from "@/lib/v3-test-certificate-crypto";
export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function GET(req:Request){
 const fail=()=>new Response("Test specimen unavailable",{status:404,headers:{"Cache-Control":"no-store"}});
 const a=await currentAccount(),q=new URL(req.url).searchParams,id=q.get("draft_id")||"",format=q.get("format")||"pdf";
 if(!revisedEnabled()||!a||!["pdf","proof"].includes(format)||!/^[0-9a-f-]{36}$/i.test(id))return fail();
 const r=await revisedRequest("certificate_artifact_read",{draft_id:id});
 if(!r||r.draft_id!==id||typeof r.pdf_base64!=="string"||r.pdf_base64.length>1000000)return fail();
 const bytes=Buffer.from(r.pdf_base64,"base64");if(digest(bytes)!==r.sha256)return fail();
 const isStaff=a.aal==="aal2"&&a.roles.some(x=>x==="v3_officer"||x==="v3_reviewer");
 const publicKey=process.env.NIMENA_V3_TEST_CERTIFICATE_PUBLIC_KEY_B64;
 const valid=!!publicKey&&typeof r.manifest==="string"&&typeof r.signature_base64==="string"&&verifyTestArtifact(bytes,r.manifest,r.signature_base64,Buffer.from(publicKey,"base64").toString("utf8"),r);
 if(!isStaff&&(!valid||r.state!=="endorsed_test"||r.current!==true))return fail();
 const headers={"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff","Referrer-Policy":"no-referrer"};
 if(format==="proof"){if(!valid)return fail();return Response.json({scope:"TEST ONLY - NOT AN OFFICIAL CREDENTIAL",current:r.current&&r.state==="endorsed_test",manifest:r.manifest,signature_base64:r.signature_base64,public_key_pem:Buffer.from(publicKey!,"base64").toString("utf8")},{headers:{...headers,"Content-Disposition":'attachment; filename="nimena-test-endorsement.json"'}});}
 if(r.state==="endorsed_test"&&!valid)return fail();
 return new Response(new Uint8Array(bytes).buffer,{headers:{...headers,"Content-Type":"application/pdf","Content-Disposition":'attachment; filename="nimena-test-specimen.pdf"'}});
}
