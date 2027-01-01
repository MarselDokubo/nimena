import {currentAccount} from "@/lib/account-session";
import {revisedEnabled} from "@/lib/v3-isolated";
import {certificateSpecimenPDF} from "@/lib/v2-certificate-specimen";
export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function GET(req:Request){
 const fail=()=>new Response("Certificate design unavailable",{status:404,headers:{"Cache-Control":"no-store"}});
 if(!revisedEnabled())return fail();
 const a=await currentAccount(),grade=new URL(req.url).searchParams.get("grade")||"";
 if(a?.aal!=="aal2"||!a.roles.some(r=>["v3_admin","v3_auditor","v3_officer","v3_reviewer"].includes(r))||!["student","graduate","associate","corporate","fellow","honorary"].includes(grade))return fail();
 const pdf=certificateSpecimenPDF({name:"Sample Member",grade,reference:"SPECIMEN-"+grade.toUpperCase()});
 return new Response(new Uint8Array(pdf).buffer,{headers:{"Content-Type":"application/pdf","Content-Disposition":'attachment; filename="nimena-'+grade+'-certificate-specimen.pdf"',"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff"}});
}
