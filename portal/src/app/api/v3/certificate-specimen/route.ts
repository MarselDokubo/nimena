import {currentAccount} from "@/lib/account-session";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
import {certificateSpecimenPDF} from "@/lib/v2-certificate-specimen";
export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function GET(req:Request){
 const fail=()=>new Response("Specimen unavailable",{status:404,headers:{"Cache-Control":"no-store"}});
 if(!revisedEnabled())return fail();
 const a=await currentAccount(),p=new URL(req.url).searchParams,id=p.get("case_id")||"",office=p.get("office")||"";
 if(a?.aal!=="aal2"||!a.roles.some(r=>r==="v3_officer"||r==="v3_reviewer")||!["secretariat","national_chair"].includes(office)||!/^[0-9a-f-]{36}$/i.test(id))return fail();
 const d=await revisedRequest("certificate_detail",{case_id:id,office});
 if(!d?.current||d.case_id!==id||typeof d.name!=="string"||typeof d.grade!=="string"||typeof d.number!=="string")return fail();
 return new Response(new Uint8Array(certificateSpecimenPDF({name:d.name,grade:d.grade,reference:d.number})).buffer,{headers:{"Content-Type":"application/pdf","Content-Disposition":'attachment; filename="nimena-v3-unsigned-specimen.pdf"',"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff"}});
}
