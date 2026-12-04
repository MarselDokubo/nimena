"use server";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { policyCatalog,policyCode } from "@/lib/membership-policy";
import { authConfig,currentAccount,sessionCookie } from "@/lib/account-session";

export async function saveDraft(form: FormData) {
  const account = await currentAccount();
  if (!account || !account.roles.includes("applicant")) redirect("/");
  const config = authConfig();
  const token = (await cookies()).get(sessionCookie)?.value;
  if (!config || !token) redirect("/");
  const section = form.get("section");
  const fields: Record<string,Record<string,number>> = {grade:{grade_code:40,route_code:40},personal:{full_name:150,telephone:40},qualifications:{qualification:2000},experience:{experience:4000}};
  if(typeof section!=="string" || !Object.hasOwn(fields,section)) redirect("/account?draft=invalid");
  const limits=fields[section];
  const back="/account?workspace=applicant&section="+section;
  const data: Record<string,string> = {};
  for (const [field,max] of Object.entries(limits)) {
    const value = form.get(field);
    if (typeof value !== "string" || value.length > max) redirect(back+"&draft=invalid");
    data[field] = value.trim();
  }
  if(section==="grade"){
    const catalog=await policyCatalog();
    if(!catalog||!catalog.grades.some(g=>g.code===data.grade_code&&g.admission_mode==="application")||!catalog.routes.some(r=>r.grade_code===data.grade_code&&r.code===data.route_code)) redirect(back+"&draft=invalid");
    data.policy_code=policyCode;
  }
  let saved = false;
  try {
    const headers = {apikey:config.key,Authorization:"Bearer "+token,"Content-Type":"application/json",Prefer:"return=representation"};
    const endpoint = config.url+"/rest/v1/application_drafts";
    const filter = "?user_id=eq."+encodeURIComponent(account.id);
    const existing = await fetch(endpoint+filter+"&select=user_id",{headers,cache:"no-store",signal:AbortSignal.timeout(8000)});
    if (existing.ok) {
      const rows = await existing.json();
      if (Array.isArray(rows)) {
        const response = await fetch(endpoint+(rows.length?filter:""),{method:rows.length?"PATCH":"POST",headers,body:JSON.stringify(rows.length?data:{...data,user_id:account.id}),cache:"no-store",signal:AbortSignal.timeout(8000)});
        if(response.ok) { const result=await response.json(); saved=Array.isArray(result)&&result.length===1; }
      }
    }
  } catch { /* Keep upstream errors out of the UI. */ }
  const next:Record<string,string>={grade:"personal",personal:"qualifications",qualifications:"experience",experience:"documents"};
  redirect(saved?"/account?workspace=applicant&section="+next[section]+"&draft=saved":back+"&draft=failed");
}
