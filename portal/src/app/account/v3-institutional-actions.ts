"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {revisedEnabled,revisedRequest} from "@/lib/v3-isolated";
export async function institutionalAction(form:FormData){
 const a=await currentAccount();if(!revisedEnabled()||!a||a.aal!=="aal2"||!a.roles.some(r=>r==="v3_officer"||r==="v3_reviewer"))redirect("/");
 const val=(k:string)=>String(form.get(k)||"").trim(),id=val("case_id"),office=val("office"),revision=Number(val("revision"));
 if(!/^[0-9a-f-]{36}$/i.test(id)||!Number.isSafeInteger(revision)||revision<1||!["secretariat","committee","board","committee_chair","board_chair","national_chair","council","council_chair","finance"].includes(office))redirect("/account?workspace=revised&result=invalid");
 const record:Record<string,unknown>={};
 for(const k of ["reason","authority_reference","meeting_reference","quorum_reference","conditions","register_reference","identity_reference","contribution_reference","motion_reference","effective_date","conditions_evidence","recognition_evidence","recognition_date","payer_basis","payer_email","funding_authority"])record[k]=val(k);
 for(const k of ["collective_record","quorum_confirmed","nonmember_checked","package_checked","collective_motion_checked","conflict_free","sandbox_only","payments_checked","conditions_checked","new_member_checked","source_checked","recognition_checked","recovery_checked","identity_checked","nominators_not_nominee"])record[k]=form.get(k)==="on";
 const amount=val("conferral_amount_ngn");if(/^\d{1,10}(\.\d{1,2})?$/.test(amount))record.conferral_amount_minor=Math.round(Number(amount)*100);
 const r=await revisedRequest("institutional_action",{case_id:id,revision,office,action:val("action"),last_event:val("last_event"),list_id:val("list_id"),finance_id:val("finance_id"),conflict_free:record.conflict_free?"yes":"no",record});
 redirect("/account?workspace=revised&view=institutional&case="+id+"&office="+office+"&result="+(r?.id?"institutional_saved":"institutional_blocked"));
}
