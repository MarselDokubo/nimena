"use server";
import {redirect} from "next/navigation";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
export async function markNoticeRead(form:FormData){
 const id=String(form.get("id")||""),filter=String(form.get("filter")||"");
 if(revisedEnabled()){if(id==="all")await revisedRequest("notice_read_all");else if(/^[0-9a-f-]{36}$/i.test(id))await revisedRequest("notice_read",{id});}
 redirect("/account?workspace=revised&view=notices"+(filter==="unread"||filter==="read"?"&section="+filter:""));
}
