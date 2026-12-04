"use server";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { authConfig,currentAccount,sessionCookie } from "@/lib/account-session";

export async function saveDraft(form: FormData) {
  const account = await currentAccount();
  if (!account || !account.roles.includes("applicant")) redirect("/");
  const config = authConfig();
  const token = (await cookies()).get(sessionCookie)?.value;
  if (!config || !token) redirect("/");
  const limits = {full_name:150,telephone:40,qualification:2000,experience:4000};
  const data: Record<string,string> = {};
  for (const [field,max] of Object.entries(limits)) {
    const value = form.get(field);
    if (typeof value !== "string" || value.length > max) redirect("/account?draft=invalid");
    data[field] = value.trim();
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
  redirect(saved?"/account?draft=saved":"/account?draft=failed");
}
