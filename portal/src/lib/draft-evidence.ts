import {cookies} from "next/headers";
import {authConfig,currentAccount,sessionCookie} from "@/lib/account-session";
export const bucket="nimena-draft-evidence";
export const categories:Record<string,string>={academic:"Academic certificates and transcripts",enrolment:"Enrolment or training evidence",professional:"Professional registration or membership",employment:"Employment and practice evidence",competency:"Certificate of Competency",sea_service:"Verified sea-service records",safety:"STCW safety and ancillary training",portfolio:"Professional competence portfolio",reference:"Professional references",cpd:"CPD and training records",other:"Other supporting evidence"};
export function suggested(route?:string|null){
 const map:Record<string,string[]>={ST1:["enrolment"],ST2:["enrolment"],ST3:["enrolment","employment"],GM1:["academic"],GM2:["competency","enrolment","sea_service"],GM3:["academic","employment"],AM1:["academic","employment"],AM2:["academic","employment"],AM3:["employment","portfolio"],CM1:["professional","employment","reference"],CM2:["academic","employment","portfolio","reference"],CM3:["competency","sea_service","safety","portfolio","cpd","reference"],CM4:["academic","employment","portfolio","reference"],CM5:["professional","employment","reference"]};
 return map[route||""]||[];
}
export async function evidenceSession(){
 const account=await currentAccount(),config=authConfig(),token=(await cookies()).get(sessionCookie)?.value;
 if(!account?.roles.includes("applicant")||!config||!token)return null;
 return {account,base:config.url+"/storage/v1",headers:{apikey:config.key,Authorization:"Bearer "+token}};
}
export type Evidence={category:string;name:string;size:number};
export async function listEvidence():Promise<Evidence[]|null>{
 const session=await evidenceSession();if(!session)return null;
 try{
 const groups=await Promise.all(Object.keys(categories).map(async category=>{
 const res=await fetch(session.base+"/object/list/"+bucket,{method:"POST",headers:{...session.headers,"Content-Type":"application/json"},body:JSON.stringify({prefix:session.account.id+"/"+category,limit:1000,offset:0}),cache:"no-store",signal:AbortSignal.timeout(8000)});
 if(!res.ok)throw Error("Unavailable");
 const rows=await res.json();if(!Array.isArray(rows))throw Error("Invalid list");
 return rows.filter(r=>r.id&&typeof r.name==="string").map(r=>({category,name:r.name as string,size:Number(r.metadata?.size||0)}));
 }));
 return groups.flat();
 }catch{return null}
}
export function safeObjectName(name:string){return /^[0-9a-f-]{36}_[A-Za-z0-9_.-]{1,120}$/.test(name)&&!name.includes("..")}

export async function passportPhoto():Promise<{name:string;src:string}|null>{
 const session=await evidenceSession();if(!session)return null;
 for(const name of ["portrait.jpg","portrait.png"]){
  try{
   const res=await fetch(session.base+"/object/authenticated/"+bucket+"/"+session.account.id+"/passport/"+name,{headers:session.headers,cache:"no-store",signal:AbortSignal.timeout(8000)});
   if(!res.ok)continue;
   const bytes=Buffer.from(await res.arrayBuffer());
   if(bytes.length>3145728)continue;
   const jpg=name.endsWith(".jpg");
   if(jpg?!(bytes[0]===255&&bytes[1]===216&&bytes[2]===255):![137,80,78,71,13,10,26,10].every((v,i)=>bytes[i]===v))continue;
   return {name,src:"data:"+(jpg?"image/jpeg":"image/png")+";base64,"+bytes.toString("base64")};
  }catch{}
 }
 return null;
}
