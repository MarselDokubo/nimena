"use server";
import {redirect} from "next/navigation";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
export async function markNoticeRead(form:FormData){
 const id=String(form.get("id")||"");if(revisedEnabled()&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id))await revisedRequest("notice_read",{id});
 redirect("/account?workspace=revised&view=notices");
}
