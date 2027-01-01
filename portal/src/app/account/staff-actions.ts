"use server";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {revalidatePath} from "next/cache";
const roles:Record<string,string>={start_review:"membership_officer",forward:"membership_officer",request_correction:"membership_officer",recommend:"committee_reviewer",approve:"council_approver",decline:"council_approver",invoice:"finance_officer",verify_payment:"finance_officer",activate:"membership_officer"};
export async function staffAction(_prev:{message:string},form:FormData){
 const account=await currentAccount(),action=String(form.get("operation")||""),id=String(form.get("id")||""),note=String(form.get("note")||"").trim(),amount=String(form.get("amount")||"");
 if(!account||!Object.hasOwn(roles,action)||!account.roles.includes(roles[action])||!/^[0-9a-f-]{36}$/.test(id)||note.length<3||note.length>2000)return {message:"Check permissions and decision note."};
 const kobo=amount===""?null:Number(amount)*100;
 if(action==="invoice"&&(amount===""||kobo===null||!Number.isSafeInteger(kobo)||kobo<0||kobo>10000000000))return {message:"Enter a valid test amount."};
 const r=await workflowRequest("rpc/advance_test_application",{p_id:id,p_action:action,p_note:note,p_amount:kobo});
 if(!r?.ok)return {message:"Operation not completed. Confirm MFA, permissions and current application status."};
 revalidatePath("/account");return {message:"Test workflow action recorded."};
}
