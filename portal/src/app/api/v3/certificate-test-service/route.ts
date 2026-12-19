import {createPrivateKey,createPublicKey} from "node:crypto";
import {NextResponse} from "next/server";
import {certificateSpecimenPDF} from "@/lib/v2-certificate-specimen";
import {digest,testSign,verifyTestArtifact} from "@/lib/v3-test-certificate-crypto";
export const runtime="nodejs";
export const maxDuration=30;
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const fail=(status=403)=>NextResponse.json({state:"unavailable"},{status,headers:{"Cache-Control":"no-store"}});
// Availability only; never expose keys, case data or signer identity.
export async function GET(){
 let ready=process.env.VERCEL_ENV==="production"&&process.env.NIMENA_V3_TEST_CERTIFICATE_ENABLED==="true"&&process.env.NEXT_PUBLIC_SUPABASE_URL==="https://ofsnlymotwxncsedxdbg.supabase.co"&&!!process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY&&!!process.env.SUPABASE_SECRET_KEY&&!!process.env.NIMENA_V3_TEST_CERTIFICATE_PRIVATE_KEY_B64&&!!process.env.NIMENA_V3_TEST_CERTIFICATE_PUBLIC_KEY_B64;
 if(ready){try{const priv=createPrivateKey(Buffer.from(process.env.NIMENA_V3_TEST_CERTIFICATE_PRIVATE_KEY_B64!,"base64").toString("utf8")),pub=createPublicKey(Buffer.from(process.env.NIMENA_V3_TEST_CERTIFICATE_PUBLIC_KEY_B64!,"base64").toString("utf8"));ready=priv.asymmetricKeyType==="ed25519"&&pub.asymmetricKeyType==="ed25519"&&createPublicKey(priv).export({type:"spki",format:"der"}).equals(pub.export({type:"spki",format:"der"}));}catch{ready=false;}}
 return NextResponse.json({state:ready?"available":"unavailable",scope:"evaluation-specimens"},{status:ready?200:503,headers:{"Cache-Control":"no-store"}});
}
export async function POST(req:Request){
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,pub=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,secret=process.env.SUPABASE_SECRET_KEY,privateKey=process.env.NIMENA_V3_TEST_CERTIFICATE_PRIVATE_KEY_B64,publicKey=process.env.NIMENA_V3_TEST_CERTIFICATE_PUBLIC_KEY_B64;
 if(process.env.VERCEL_ENV!=="production"||process.env.NIMENA_V3_TEST_CERTIFICATE_ENABLED!=="true"||url!=="https://ofsnlymotwxncsedxdbg.supabase.co"||!pub||!secret||!privateKey||!publicKey)return fail(503);
 const auth=req.headers.get("authorization")||"";if(!/^Bearer [A-Za-z0-9._-]{20,8192}$/.test(auth))return fail(401);
 let b:Record<string,unknown>;try{const raw=await req.text();if(raw.length>6000)return fail(400);b=JSON.parse(raw);if(!b||typeof b!=="object"||Array.isArray(b))return fail(400);}catch{return fail(400);}
 if(typeof b.draft_id!=="string"||!uuid.test(b.draft_id)||!["render","endorse"].includes(String(b.operation))||!Number.isSafeInteger(b.revision)||!Number.isSafeInteger(b.version)||b.conflict_free!=="yes"||typeof b.reason!=="string"||b.reason.length<3||b.reason.length>2000)return fail(400);
 try{
 const rpc=async(name:string,body:Record<string,unknown>,service=false)=>{const r=await fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:service?{apikey:secret,...(!secret.startsWith("sb_secret_")?{Authorization:"Bearer "+secret}:{}),"Content-Type":"application/json"}:{apikey:pub,Authorization:auth,"Content-Type":"application/json"},body:JSON.stringify(body),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(8000)});return r.ok?await r.json():null;};
 const packet=await rpc("v3_isolated_workspace",{op:"certificate_artifact_authorize",p:{draft_id:b.draft_id,revision:b.revision,version:b.version,operation:b.operation,reason:b.reason,conflict_free:b.conflict_free,digest:b.digest,reviewed_exact:b.reviewed_exact}});
 if(!packet||packet.draft_id!==b.draft_id||packet.revision!==b.revision||packet.version!==b.version||!uuid.test(packet.ticket)||!uuid.test(packet.actor)||!uuid.test(packet.case_id))return fail();
 let output:Record<string,unknown>;
 if(b.operation==="render"){
 const s=packet.snapshot;if(s?.test_only!==true||typeof s.name!=="string"||typeof s.grade!=="string"||typeof s.membership_number!=="string"||s.name.length>110||/[^\x20-\x7e]/.test(s.name))return fail(409);
 const bytes=certificateSpecimenPDF({name:s.name,grade:s.grade,reference:s.membership_number+" / version "+packet.version,evaluationEndorsement:true});
 output={ticket:packet.ticket,pdf_base64:Buffer.from(bytes).toString("base64"),digest:digest(bytes)};
 }else{
 if(typeof packet.pdf_base64!=="string"||packet.pdf_base64.length>1000000||packet.digest!==b.digest||b.reviewed_exact!=="yes")return fail();
 const bytes=Buffer.from(packet.pdf_base64,"base64"),proof=testSign(bytes,packet,Buffer.from(privateKey,"base64").toString("utf8"));
 if(!verifyTestArtifact(bytes,proof.manifest,proof.signature,Buffer.from(publicKey,"base64").toString("utf8"),{draft_id:packet.draft_id,case_id:packet.case_id,version:packet.version,case_revision:packet.revision,sha256:packet.digest,signer_id:packet.actor,key_id:proof.key_id,endorsed_at:packet.issued_at}))return fail(503);
 output={ticket:packet.ticket,...proof};
 }
 const done=await rpc("v3_certificate_artifact_finish",{p:output},true);
 return done?.id===b.draft_id?NextResponse.json({state:"saved"},{headers:{"Cache-Control":"no-store"}}):fail(409);
 }catch{return fail(503);}
}
