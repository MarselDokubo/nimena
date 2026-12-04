"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
export async function submitApplication(_state:{error:string},form:FormData):Promise<{error:string}>{
 const account=await currentAccount();if(!account?.roles.includes("applicant"))return {error:"Applicant access required."};
 const name=form.get("signature");
 if(typeof name!=="string"||!name.trim()||name.length>150||form.get("declaration")!=="yes")return {error:"Enter your full name and confirm the declaration."};
 const res=await workflowRequest("rpc/submit_test_application",{p_signature:name,p_declaration:true});
 if(!res?.ok){return {error:"Submission could not be completed. Confirm your saved full name, personal details, photograph, qualifications, applicable experience and supporting evidence."};}
 redirect("/account?workspace=applicant&section=review");
}
