"use server";
import {redirect} from "next/navigation";
import {bucket,categories,evidenceSession,listEvidence,safeObjectName} from "@/lib/draft-evidence";
const back="/account?workspace=applicant&section=documents";
export async function uploadEvidence(form:FormData):Promise<{error:string;file?:{category:string;name:string;size:number}}>{
 const session=await evidenceSession();if(!session)redirect("/");
 const category=form.get("category"),file=form.get("file");
 if(typeof category!=="string"||!Object.hasOwn(categories,category))return {error:"Select an evidence category."};
 if(!(file instanceof File)||file.size===0||file.size>3145728)return {error:"Choose a file of up to 3 MB."};
 const types:Record<string,string>={"application/pdf":"pdf","image/jpeg":"jpg","image/png":"png"};
 if(!Object.hasOwn(types,file.type))return {error:"Use PDF, JPG or PNG files."};
 const bytes=new Uint8Array(await file.arrayBuffer());
 const valid=file.type==="application/pdf"?bytes[0]===37&&bytes[1]===80&&bytes[2]===68&&bytes[3]===70&&bytes[4]===45:file.type==="image/jpeg"?bytes[0]===255&&bytes[1]===216&&bytes[2]===255:[137,80,78,71,13,10,26,10].every((v,i)=>bytes[i]===v);
 if(!valid)return {error:"The file content does not match its selected format."};
 const existing=await listEvidence();if(!existing)return {error:"Document storage is temporarily unavailable."};
 if(existing.length>=20)return {error:"A maximum of 20 documents is allowed during testing."};
 const stem=file.name.replace(/\.[^.]*$/,"").replace(/[^A-Za-z0-9_-]/g,"_").slice(0,90)||"document";
 const name=crypto.randomUUID()+"_"+stem+"."+types[file.type];
 let ok=false;
 try{
 const res=await fetch(session.base+"/object/"+bucket+"/"+session.account.id+"/"+category+"/"+name,{method:"POST",headers:{...session.headers,"Content-Type":file.type,"x-upsert":"false"},body:bytes,cache:"no-store",signal:AbortSignal.timeout(20000)});
 ok=res.ok;
 }catch{}
 if(!ok)return {error:"Upload failed. Please select the file again and retry."};
 return {error:"",file:{category,name,size:file.size}};
}
export async function removeEvidence(form:FormData){
 const session=await evidenceSession();if(!session)redirect("/");
 const category=form.get("category"),name=form.get("name");
 if(typeof category!=="string"||!Object.hasOwn(categories,category)||typeof name!=="string"||!safeObjectName(name))redirect(back+"&document=failed");
 let ok=false;
 try{const res=await fetch(session.base+"/object/"+bucket,{method:"DELETE",headers:{...session.headers,"Content-Type":"application/json"},body:JSON.stringify({prefixes:[session.account.id+"/"+category+"/"+name]}),cache:"no-store",signal:AbortSignal.timeout(10000)});ok=res.ok;}catch{}
 redirect(back+(ok?"&document=removed":"&document=failed"));
}

export async function uploadPassport(_state:{error:string},form:FormData):Promise<{error:string}>{
 const session=await evidenceSession();if(!session)redirect("/");
 const file=form.get("photo");
 if(!(file instanceof File)||!file.size||file.size>3145728||!["image/jpeg","image/png"].includes(file.type))return {error:"Choose a JPG or PNG photograph of up to 3 MB."};
 const bytes=new Uint8Array(await file.arrayBuffer());
 const jpg=file.type==="image/jpeg";
 if(jpg?!(bytes[0]===255&&bytes[1]===216&&bytes[2]===255):![137,80,78,71,13,10,26,10].every((v,i)=>bytes[i]===v))return {error:"The photograph does not match its file format."};
 const existing=await (await import("@/lib/draft-evidence")).passportPhoto();
 if(existing){const incoming="data:"+file.type+";base64,"+Buffer.from(bytes).toString("base64");return {error:existing.src===incoming?"":"Remove the existing photograph before adding another."};}
 let ok=false;
 try{const res=await fetch(session.base+"/object/"+bucket+"/"+session.account.id+"/passport/portrait."+(jpg?"jpg":"png"),{method:"POST",headers:{...session.headers,"Content-Type":file.type,"x-upsert":"false"},body:bytes,cache:"no-store",signal:AbortSignal.timeout(20000)});ok=res.ok;}catch{}
 if(!ok)return {error:"Photograph upload failed. Please retry."};
 return {error:""};
}
export async function removePassport(form:FormData){
 const session=await evidenceSession();if(!session)redirect("/");
 const name=form.get("name");if(name!=="portrait.jpg"&&name!=="portrait.png")redirect("/account?workspace=applicant&section=personal&document=failed");
 let ok=false;
 try{const res=await fetch(session.base+"/object/"+bucket,{method:"DELETE",headers:{...session.headers,"Content-Type":"application/json"},body:JSON.stringify({prefixes:[session.account.id+"/passport/"+name]}),cache:"no-store",signal:AbortSignal.timeout(10000)});ok=res.ok;}catch{}
 redirect("/account?workspace=applicant&section=personal&document="+(ok?"photo_removed":"failed"));
}
