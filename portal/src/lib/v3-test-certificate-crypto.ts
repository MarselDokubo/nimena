import {createHash,createPrivateKey,createPublicKey,sign,verify} from "node:crypto";
export const digest=(bytes:Uint8Array)=>createHash("sha256").update(bytes).digest("hex");
// A separate test key only. The signed bytes are the exact JSON manifest string; no reserialization.
export function testSign(pdf:Uint8Array,context:{draft_id:string;case_id:string;revision:number;version:number;actor:string;issued_at:string;digest:string},privatePem:string){
 const privateKey=createPrivateKey(privatePem);if(privateKey.asymmetricKeyType!=="ed25519"||digest(pdf)!==context.digest)throw Error("Invalid test signing packet");
 const publicKey=createPublicKey(privateKey),key_id=digest(publicKey.export({type:"spki",format:"der"}) as Buffer);
 const manifest=JSON.stringify({scope:"NIMENA_V3_TEST_SPECIMEN",draft_id:context.draft_id,case_id:context.case_id,revision:context.revision,version:context.version,sha256:context.digest,signer_id:context.actor,key_id,endorsed_at:context.issued_at});
 return {manifest,signature:sign(null,Buffer.from(manifest),privateKey).toString("base64"),key_id};
}
export function verifyTestArtifact(pdf:Uint8Array,manifest:string,signature:string,publicPem:string,expected:{draft_id:string;case_id:string;version:number;case_revision:number;sha256:string;signer_id:string;key_id:string;endorsed_at:string}){
 try{
 const key=createPublicKey(publicPem),m=JSON.parse(manifest);
 return key.asymmetricKeyType==="ed25519"&&digest(key.export({type:"spki",format:"der"}) as Buffer)===expected.key_id&&m.scope==="NIMENA_V3_TEST_SPECIMEN"&&m.draft_id===expected.draft_id&&m.case_id===expected.case_id&&m.version===expected.version&&m.revision===expected.case_revision&&m.sha256===expected.sha256&&m.sha256===digest(pdf)&&m.signer_id===expected.signer_id&&m.key_id===expected.key_id&&new Date(m.endorsed_at).getTime()===new Date(expected.endorsed_at).getTime()&&verify(null,Buffer.from(manifest),key,Buffer.from(signature,"base64"));
 }catch{return false;}
}
