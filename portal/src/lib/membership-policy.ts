import { cookies } from "next/headers";
import { authConfig,sessionCookie } from "@/lib/account-session";
export const policyCode="schedule3-draft-2026";
export type Grade={code:string;name:string;designation:string;admission_mode:string};
export type Route={grade_code:string;code:string;title:string;clause:string;guidance:string};
export type Rule={grade_code:string;route_code:string;metric:string;comparison:string;threshold:number;unit:string;clause:string};
export async function policyCatalog(){
 const config=authConfig(),token=(await cookies()).get(sessionCookie)?.value;
 if(!config||!token)return null;
 const headers={apikey:config.key,Authorization:"Bearer "+token};
 try{
  async function read(table:string,fields:string,filter:string){
   const res=await fetch(config!.url+"/rest/v1/"+table+"?select="+fields+"&"+filter,{headers,cache:"no-store",signal:AbortSignal.timeout(8000)});
   if(!res.ok)throw new Error("Policy unavailable");
   const rows=await res.json();if(!Array.isArray(rows))throw new Error("Invalid policy");return rows;
  }
  const [versions,grades,routes,rules]=await Promise.all([
   read("policy_versions","code,title,status","code=eq."+policyCode),
   read("membership_grades","code,name,designation,admission_mode","policy_code=eq."+policyCode),
   read("membership_routes","grade_code,code,title,clause,guidance","policy_code=eq."+policyCode+"&order=code"),
   read("eligibility_rules","grade_code,route_code,metric,comparison,threshold,unit,clause","policy_code=eq."+policyCode)
  ]);
  if(versions.length!==1||versions[0].status!=="draft"||grades.length!==6||routes.length!==16||rules.length!==10)return null;
  return {version:versions[0] as {code:string;title:string;status:string},grades:grades as Grade[],routes:routes as Route[],rules:rules as Rule[]};
 }catch{return null}
}
