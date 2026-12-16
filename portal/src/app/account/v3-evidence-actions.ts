"use server";
import {cookies} from "next/headers";
import {authConfig,currentAccount,sessionCookie} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
import type {V3File,V3Photo} from "./v3-evidence-types";
const bucket="nimena-v3-evidence";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const criterion=/^[a-z][a-z0-9_]{0,79}$/;
const filename=/^[0-9a-f-]{36}_[A-Za-z0-9_-]{1,90}\.(pdf|jpg|png)$/;
const mime:Record<string,string>={"application/pdf":"pdf","image/jpeg":"jpg","image/png":"png"};
async function session(id:string,write=false){
 if(!uuid.test(id)||!revisedEnabled())return null;
 const account=await currentAccount(),config=authConfig(),token=(await cookies()).get(sessionCookie)?.value;
 if(!account||!config||!token||!account.roles.some(r=>r==="v3_applicant"||r==="v3_nominator"))return null;
 const d=await revisedRequest("detail",{case_id:id});
 if(!d?.case||d.case.owner_id!==account.id||(write&&d.case.state!=="draft"))return null;
 return {account,base:config.url+"/storage/v1",headers:{apikey:config.key,Authorization:"Bearer "+token},grade:d.case.grade};
}
export async function v3Files(id:string):Promise<V3File[]|null>{
 if(!await session(id))return null;
 try{const r=await workflowRequest("rpc/v3_case_files",{p_case:id});if(!r?.ok)return null;const rows=await r.json();
 return Array.isArray(rows)?rows.filter(x=>typeof x.criterion==="string"&&criterion.test(x.criterion)&&typeof x.name==="string"&&filename.test(x.name)&&Number.isFinite(x.size)):null;
 }catch{return null;}
}
const signature=(bytes:Uint8Array,type:string)=>(type==="application/pdf"?[37,80,68,70,45]:type==="image/jpeg"?[255,216,255]:[137,80,78,71,13,10,26,10]).every((v,i)=>bytes[i]===v);
const path=(owner:string,id:string,kind:string,name:string)=>[owner,id,kind,name].map(encodeURIComponent).join("/");
export async function v3Photo(id:string,files:V3File[]|null):Promise<V3Photo|null>{
 const s=await session(id),f=files?.find(x=>x.criterion==="passport"&&/\.(jpg|png)$/.test(x.name)&&filename.test(x.name));
 if(!s||!f)return null;
 try{const r=await fetch(s.base+"/object/authenticated/"+bucket+"/"+path(s.account.id,id,"passport",f.name),{headers:s.headers,cache:"no-store",redirect:"error",signal:AbortSignal.timeout(8000)});
 if(!r.ok)return null;const bytes=new Uint8Array(await r.arrayBuffer()),type=f.name.endsWith(".jpg")?"image/jpeg":"image/png";
 return bytes.length<=3145728&&signature(bytes,type)?{name:f.name,src:"data:"+type+";base64,"+Buffer.from(bytes).toString("base64")}:null;
 }catch{return null;}
}
export async function v3UploadEvidence(form:FormData):Promise<{error:string;document?:V3File;photo?:V3Photo}>{
 const id=String(form.get("case_id")||""),kind=String(form.get("criterion")||""),file=form.get("file");
 const s=await session(id,true);if(!s||!criterion.test(kind))return {error:"Draft unavailable or session expired."};
 if(!(file instanceof File)||!file.size||file.size>3145728||!Object.hasOwn(mime,file.type)||(kind==="passport"&&(file.type==="application/pdf"||s.grade==="honorary")))return {error:"Choose a valid file of up to 3 MB."};
 const bytes=new Uint8Array(await file.arrayBuffer());if(!signature(bytes,file.type))return {error:"File content does not match the selected format."};
 const files=await v3Files(id);if(!files)return {error:"Document storage unavailable. Retry later."};
 if(kind==="passport"?files.some(x=>x.criterion==="passport"):files.filter(x=>x.criterion!=="passport").length>=20)return {error:"Document limit reached. Remove an existing draft file first."};
 const stem=kind==="passport"?"portrait":file.name.replace(/\.[^.]*$/,"").replace(/[^A-Za-z0-9_-]/g,"_").slice(0,90)||"document";
 const name=crypto.randomUUID()+"_"+stem+"."+mime[file.type];
 try{const r=await fetch(s.base+"/object/"+bucket+"/"+path(s.account.id,id,kind,name),{method:"POST",headers:{...s.headers,"Content-Type":file.type,"x-upsert":"false"},body:bytes,cache:"no-store",redirect:"error",signal:AbortSignal.timeout(20000)});
 if(!r.ok)return {error:"Upload was rejected. Check the draft and document category."};
 return {error:"",document:{criterion:kind,name,size:file.size},...(kind==="passport"?{photo:{name,src:"data:"+file.type+";base64,"+Buffer.from(bytes).toString("base64")}}:{})};
 }catch{return {error:"Upload could not be confirmed. Refresh the draft before retrying."};}
}
export async function v3RemoveEvidence(id:string,kind:string,name:string):Promise<{error:string}>{
 const s=await session(id,true);if(!s||!criterion.test(kind)||!filename.test(name))return {error:"Invalid document or draft unavailable."};
 try{const r=await fetch(s.base+"/object/"+bucket,{method:"DELETE",headers:{...s.headers,"Content-Type":"application/json"},body:JSON.stringify({prefixes:[s.account.id+"/"+id+"/"+kind+"/"+name]}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(10000)});
 if(!r.ok)return {error:"Removal could not be confirmed."};
 const list=await v3Files(id);return list&&!list.some(x=>x.criterion===kind&&x.name===name)?{error:""}:{error:"Removal could not be confirmed. Refresh before retrying."};
 }catch{return {error:"Removal could not be confirmed. Refresh before retrying."};}
}
