import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {certificateSpecimenPDF} from "@/lib/v2-certificate-specimen";
export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function GET(request:Request){
 const account=await currentAccount(),p=new URL(request.url).searchParams,office=p.get("office")||"",id=p.get("case")||"";
 const fail=()=>new Response("Not found",{status:404});
 if(account?.aal!=="aal2"||!["committee","secretariat","national_chair"].includes(office))return fail();
 const r=await workflowRequest("rpc/v2_certificate_workspace",{p_office:office});
 if(!r?.ok)return fail();
 const d=await r.json();if(d?.office!==office)return fail();
 let specimen={name:"Sample Test Applicant",grade:"corporate",reference:"SPECIMEN-NOT-ISSUED"};
 if(id){
 if(office!=="secretariat"||!Array.isArray(d.cases))return fail();
 const c=d.cases.find((x:{id:string})=>x.id===id);
 if(!c||typeof c.name!=="string"||typeof c.grade!=="string"||typeof c.reference!=="string")return fail();
 specimen={name:c.name,grade:c.grade,reference:c.reference};
 }
 return new Response(new Uint8Array(certificateSpecimenPDF(specimen)).buffer,{headers:{"Content-Type":"application/pdf","Content-Disposition":'attachment; filename="nimena-unsigned-specimen.pdf"',"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff"}});
}
