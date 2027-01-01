"use server";
import {redirect} from "next/navigation";
import {authConfig} from "@/lib/account-session";
import {evidenceSession} from "@/lib/draft-evidence";
import {workflowRequest} from "@/lib/application-workflow";
import {demoEvidence} from "@/lib/v2-demo-evidence";
import {testDocumentGroups} from "@/lib/v2-test-intake";
import {v2Files} from "./v2-evidence-actions";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const back=(id:string,section:string,result:string)=>"/account?workspace=v2&case="+id+"&section="+section+"&result="+result;
async function addFixtures(id:string,route:string){
 const session=await evidenceSession(),config=authConfig(),secret=process.env.SUPABASE_SECRET_KEY;
 if(!session||!config||!secret?.startsWith("sb_secret_")||!uuid.test(id)||!testDocumentGroups[route])return false;
 const files=await v2Files(id);if(!files)return false;
 // Do not silently replace existing uploads. Existing arbitrary files stay quarantined.
 const missing=["passport",...testDocumentGroups[route].filter(g=>!g.some(k=>files.some(f=>f.category===k))).map(g=>g[0])].filter(k=>!files.some(f=>f.category===k));
 if(files.length+missing.length>21)return false;
 for(const category of new Set(missing)){
 const spec=demoEvidence(category),name=crypto.randomUUID()+"_SYSTEM_DEMO."+spec.extension,path=session.account.id+"/"+id+"/"+category+"/"+name;
 try{
 const uploaded=await fetch(session.base+"/object/nimena-v2-evidence/"+path,{method:"POST",headers:{...session.headers,"Content-Type":spec.mime,"x-upsert":"false"},body:new Uint8Array(spec.bytes),cache:"no-store",signal:AbortSignal.timeout(10000)});
 if(!uploaded.ok)return false;
 const registered=await fetch(config.url+"/rest/v1/rpc/v2_register_generated_demo_file",{method:"POST",headers:{apikey:secret,"Content-Type":"application/json"},body:JSON.stringify({p_case:id,p_actor:session.account.id,p_path:path,p_category:category}),cache:"no-store",signal:AbortSignal.timeout(8000)});
 if(!registered.ok||await registered.json()!==true)return false;
 }catch{return false;}
 }
 return true;
}
export async function generateDemoDocuments(form:FormData){
 const id=String(form.get("case_id")||""),v=Number(form.get("version"));
 if(!uuid.test(id)||!Number.isInteger(v)||v<1||!await evidenceSession())redirect("/account?workspace=v2&result=blocked");
 const r=await workflowRequest("rpc/v2_dashboard",{}),d=r?.ok?await r.json():null;
 const c=d?.own_cases?.find((x:{id:string;version:number;stage:string;route:string})=>x.id===id&&x.version===v&&x.stage==="draft");
 if(!c)redirect(back(id,"personal","blocked"));
 const section=form.get("section")==="documents"?"documents":"personal";
 redirect(back(id,section,await addFixtures(id,c.route)?"demo_documents_added":"blocked"));
}
export async function createGraduateDemo(){
 if(process.env.NIMENA_V2_ENABLED!=="true"||!await evidenceSession())redirect("/");
 const snapshot={full_name:"Alex Demo Applicant",telephone:"00000000000",personal_profile:{surname:"Applicant",other_names:"Alex Demo",address:"Fictional demonstration address",birth_date:"1998-01-01",sex:"Prefer not to say",origin:"Fictional",residence:"Fictional"},qualification_records:[{institution:"Fictional Maritime Training Institute",qualification:"BEng",discipline:"Marine Engineering",status:"awarded",award_year:"2023",catalog_review_fields:["institution","qualification","discipline"]}],qualifications:"Fictional marine engineering qualification (test only)",experience_records:[],experience:"None declared",professional_memberships:[],engineering_registrations:[],contributions:"Demonstration record only",completed_sections:["grade","personal","qualifications","experience","memberships","registrations","contributions","documents"]};
 const r=await workflowRequest("rpc/v2_create_draft",{p_grade:"graduate",p_route:"GM1",p_snapshot:snapshot});
 const id=r?.ok?await r.json():null;
 if(typeof id!=="string"||!uuid.test(id))redirect("/account?workspace=v2&view=new&result=blocked");
 const ok=await addFixtures(id,"GM1");
 redirect(back(id,ok?"review":"personal",ok?"demo_documents_added":"blocked"));
}
