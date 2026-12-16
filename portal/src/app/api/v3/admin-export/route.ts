import {currentAccount} from "@/lib/account-session";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
import {exportFields,reportCSV} from "@/lib/v3-admin-csv";
export const runtime="nodejs";
export const dynamic="force-dynamic";
export async function GET(req:Request){
 const fail=()=>new Response("Report unavailable",{status:404,headers:{"Cache-Control":"no-store"}});
 if(!revisedEnabled())return fail();
 const a=await currentAccount();if(a?.aal!=="aal2"||!a.roles.some(r=>r==="v3_admin"||r==="v3_auditor"))return fail();
 const p=new URL(req.url).searchParams,section=p.get("section")||"",search=(p.get("q")||"").slice(0,150),page=Number(p.get("page")||"0");
 if(!Object.hasOwn(exportFields,section)||!Number.isSafeInteger(page)||page<0||page>1000)return fail();
 const rows=await revisedRequest("admin_list",{section,search,page});if(!Array.isArray(rows))return fail();
 return new Response(reportCSV(section,rows),{headers:{"Content-Type":"text/csv; charset=utf-8","Content-Disposition":'attachment; filename="nimena-v3-test-'+section+'-page-'+(page+1)+'.csv"',"Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff","Referrer-Policy":"no-referrer"}});
}
