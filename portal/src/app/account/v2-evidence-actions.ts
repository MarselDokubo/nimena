"use server";
import {evidenceSession,categories,safeObjectName} from "@/lib/draft-evidence";
import {redirect} from "next/navigation";
const bucket="nimena-v2-evidence";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const pathFor=(id:string,section:string)=>"/account?workspace=v2&case="+id+"&section="+section;
export async function v2Files(id:string){
 const session=await evidenceSession();if(!session||!uuid.test(id))return null;
 try{
 const groups=await Promise.all(["passport",...Object.keys(categories)].map(async category=>{
 const res=await fetch(session.base+"/object/list/"+bucket,{method:"POST",headers:{...session.headers,"Content-Type":"application/json"},body:JSON.stringify({prefix:session.account.id+"/"+id+"/"+category,limit:100,offset:0}),cache:"no-store",signal:AbortSignal.timeout(8000)});
 if(!res.ok)throw Error("Storage unavailable");
 const rows=await res.json();if(!Array.isArray(rows))throw Error("Invalid list");
 return rows.filter(r=>r.id&&typeof r.name==="string").map(r=>({category,name:String(r.name),size:Number(r.metadata?.size||0)}));
 }));
 return groups.flat();
 }catch{return null;}
}
export async function v2Photo(id:string){
 const session=await evidenceSession();if(!session||!uuid.test(id))return null;
 const files=await v2Files(id);const photo=files?.find(f=>f.category==="passport"&&safeObjectName(f.name)&&/\.(jpg|png)$/.test(f.name));if(!photo)return null;
 try{const res=await fetch(session.base+"/object/authenticated/"+bucket+"/"+session.account.id+"/"+id+"/passport/"+photo.name,{headers:session.headers,cache:"no-store",signal:AbortSignal.timeout(8000)});if(!res.ok)return null;const bytes=Buffer.from(await res.arrayBuffer());if(bytes.length>3145728)return null;return {name:photo.name,src:"data:"+(photo.name.endsWith(".jpg")?"image/jpeg":"image/png")+";base64,"+bytes.toString("base64")};}catch{return null;}
}
export async function v2Upload(form:FormData){
 const session=await evidenceSession();const id=String(form.get("case_id")||""),category=String(form.get("category")||"");
 if(!session||!uuid.test(id)||!(category==="passport"||Object.hasOwn(categories,category)))redirect("/account?workspace=v2&result=invalid");
 const back=pathFor(id,category==="passport"?"personal":"documents");
 const file=form.get("file");const types:Record<string,string>={"application/pdf":"pdf","image/jpeg":"jpg","image/png":"png"};
 if(!(file instanceof File)||!file.size||file.size>3145728||!Object.hasOwn(types,file.type)||(category==="passport"&&file.type==="application/pdf"))redirect(back+"&result=invalid");
 const bytes=new Uint8Array(await file.arrayBuffer());
 const valid=file.type==="application/pdf"?[37,80,68,70,45].every((v,i)=>bytes[i]===v):file.type==="image/jpeg"?[255,216,255].every((v,i)=>bytes[i]===v):[137,80,78,71,13,10,26,10].every((v,i)=>bytes[i]===v);
 if(!valid)redirect(back+"&result=invalid");
 const files=await v2Files(id);if(!files||files.filter(f=>f.category!=="passport").length>=20&&category!=="passport"||category==="passport"&&files.some(f=>f.category==="passport"))redirect(back+"&result=blocked");
 const stem=file.name.replace(/\.[^.]*$/,"").replace(/[^A-Za-z0-9_-]/g,"_").slice(0,90)||"document";
 const name=crypto.randomUUID()+"_"+stem+"."+types[file.type];let ok=false;
 try{const res=await fetch(session.base+"/object/"+bucket+"/"+session.account.id+"/"+id+"/"+category+"/"+name,{method:"POST",headers:{...session.headers,"Content-Type":file.type,"x-upsert":"false"},body:bytes,cache:"no-store",signal:AbortSignal.timeout(20000)});ok=res.ok;}catch{}
 redirect(back+"&result="+(ok?"saved":"blocked"));
}
export async function v2Remove(form:FormData){
 const session=await evidenceSession();const id=String(form.get("case_id")||""),category=String(form.get("category")||""),name=String(form.get("name")||"");
 if(!session||!uuid.test(id)||!safeObjectName(name)||!(category==="passport"||Object.hasOwn(categories,category)))redirect("/account?workspace=v2&result=invalid");
 let ok=false;try{const res=await fetch(session.base+"/object/"+bucket,{method:"DELETE",headers:{...session.headers,"Content-Type":"application/json"},body:JSON.stringify({prefixes:[session.account.id+"/"+id+"/"+category+"/"+name]}),cache:"no-store",signal:AbortSignal.timeout(10000)});ok=res.ok;}catch{}
 redirect(pathFor(id,category==="passport"?"personal":"documents")+"&result="+(ok?"saved":"blocked"));
}
