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

export async function v2UploadPassport(form:FormData):Promise<{error:string;photo?:{name:string;src:string}}> {
 const session=await evidenceSession(),id=String(form.get("case_id")||""),file=form.get("file");
 if(!session||!uuid.test(id))return {error:"Your session has expired. Sign in again."};
 if(!(file instanceof File)||!file.size||file.size>3145728||!["image/jpeg","image/png"].includes(file.type))return {error:"Choose a JPG or PNG photograph of up to 3 MB."};
 const bytes=new Uint8Array(await file.arrayBuffer()),jpg=file.type==="image/jpeg";
 if(!(jpg?[255,216,255]:[137,80,78,71,13,10,26,10]).every((v,i)=>bytes[i]===v))return {error:"The selected file does not match its image format."};
 const files=await v2Files(id);
 if(!files)return {error:"Photograph storage is temporarily unavailable."};
 if(files.some(f=>f.category==="passport"))return {error:"A photograph already exists. Remove it before uploading another."};
 const name=crypto.randomUUID()+"_portrait."+(jpg?"jpg":"png");
 try{
 const res=await fetch(session.base+"/object/"+bucket+"/"+session.account.id+"/"+id+"/passport/"+name,{method:"POST",headers:{...session.headers,"Content-Type":file.type,"x-upsert":"false"},body:bytes,cache:"no-store",signal:AbortSignal.timeout(20000)});
 if(!res.ok)return {error:"Photograph could not be uploaded. Please try again."};
 return {error:"",photo:{name,src:"data:"+file.type+";base64,"+Buffer.from(bytes).toString("base64")}};
 }catch{return {error:"Photograph upload could not be confirmed. Please refresh or retry."};}
}
export async function v2RemovePassport(id:string,name:string):Promise<{error:string}>{
 const session=await evidenceSession();
 if(!session||!uuid.test(id)||!safeObjectName(name)||!/\.(jpg|png)$/.test(name))return {error:"Invalid photograph or expired session."};
 try{
 const prefix=session.account.id+"/"+id+"/passport/"+name;
 const res=await fetch(session.base+"/object/"+bucket,{method:"DELETE",headers:{...session.headers,"Content-Type":"application/json"},body:JSON.stringify({prefixes:[prefix]}),cache:"no-store",signal:AbortSignal.timeout(10000)});
 if(!res.ok)return {error:"Could not remove photograph."};
 const files=await v2Files(id);
 if(!files||files.some(f=>f.category==="passport"&&f.name===name))return {error:"Photograph removal could not be confirmed."};
 return {error:""};
 }catch{return {error:"Could not remove photograph. Please retry."};}
}

export async function v2UploadDocument(form:FormData):Promise<{error:string;document?:{category:string;name:string;size:number}}> {
 const session=await evidenceSession(),id=String(form.get("case_id")||""),category=String(form.get("category")||""),file=form.get("file");
 if(!session||!uuid.test(id))return {error:"Your session has expired. Sign in again."};
 if(!Object.hasOwn(categories,category))return {error:"Select an evidence category first."};
 const types:Record<string,string>={"application/pdf":"pdf","image/jpeg":"jpg","image/png":"png"};
 if(!(file instanceof File)||!file.size||file.size>3145728||!Object.hasOwn(types,file.type))return {error:"Choose a PDF, JPG or PNG file of up to 3 MB."};
 const bytes=new Uint8Array(await file.arrayBuffer());
 const signature=file.type==="application/pdf"?[37,80,68,70,45]:file.type==="image/jpeg"?[255,216,255]:[137,80,78,71,13,10,26,10];
 if(!signature.every((v,i)=>bytes[i]===v))return {error:"The file does not match its declared format."};
 const files=await v2Files(id);
 if(!files)return {error:"Document storage is temporarily unavailable."};
 if(files.filter(f=>f.category!=="passport").length>=20)return {error:"Maximum of 20 supporting documents reached."};
 const stem=file.name.replace(/\.[^.]*$/,"").replace(/[^A-Za-z0-9_-]/g,"_").slice(0,90)||"document";
 const name=crypto.randomUUID()+"_"+stem+"."+types[file.type];
 try{
 const res=await fetch(session.base+"/object/"+bucket+"/"+session.account.id+"/"+id+"/"+category+"/"+name,{method:"POST",headers:{...session.headers,"Content-Type":file.type,"x-upsert":"false"},body:bytes,cache:"no-store",signal:AbortSignal.timeout(20000)});
 if(!res.ok)return {error:"Document upload failed. Please try again."};
 return {error:"",document:{category,name,size:file.size}};
 }catch{return {error:"Upload could not be confirmed. Refresh to check your document list before retrying."};}
}
export async function v2RemoveDocument(id:string,category:string,name:string):Promise<{error:string}>{
 const session=await evidenceSession();
 if(!session||!uuid.test(id)||!Object.hasOwn(categories,category)||!safeObjectName(name))return {error:"Invalid document or expired session."};
 try{
 const res=await fetch(session.base+"/object/"+bucket,{method:"DELETE",headers:{...session.headers,"Content-Type":"application/json"},body:JSON.stringify({prefixes:[session.account.id+"/"+id+"/"+category+"/"+name]}),cache:"no-store",signal:AbortSignal.timeout(10000)});
 if(!res.ok)return {error:"Document could not be removed."};
 const files=await v2Files(id);
 if(!files||files.some(f=>f.category===category&&f.name===name))return {error:"Removal could not be confirmed."};
 return {error:""};
 }catch{return {error:"Document removal failed. Please retry."};}
}
