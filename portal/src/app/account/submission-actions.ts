"use server";
import {sendSubmissionEmail} from "@/lib/submission-email";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest,ownSubmission} from "@/lib/application-workflow";
export async function submitApplication(_state:{error:string},form:FormData):Promise<{error:string}>{
 const account=await currentAccount();if(!account?.roles.includes("applicant"))return {error:"Applicant access required."};
 const name=form.get("signature");
 if(typeof name!=="string"||!name.trim()||name.length>150||form.get("declaration")!=="yes")return {error:"Enter your full name and confirm the declaration."};
 const res=await workflowRequest("rpc/submit_test_application",{p_signature:name,p_declaration:true});
 if(!res?.ok){
 const known=["Confirm declaration and enter your saved full name","Complete your draft first","Complete personal details and membership route","Complete academic and applicable experience records","Review professional memberships and registrations","Complete maritime credentials and sea service","Add a passport photograph","Add supporting test evidence","Applicant access required"];
 const problem=await res?.json().catch(()=>null);
 if(problem?.code==="P0001"&&known.includes(problem.message))return {error:problem.message+"."};
 console.error("Test submission failed",res?.status,problem?.code);
 return {error:"The submission service could not save your application. Your draft is preserved. Please retry."};
 }
 const reference=await res.json().catch(()=>null);
 const submission=await ownSubmission(account.id);
 const sent=typeof reference==="string"&&submission?.reference===reference&&await sendSubmissionEmail(account.email,reference,submission.submitted_at);
 redirect("/account?workspace=applicant&section=review&ack="+(sent?"accepted":"unavailable"));
}

export async function requestAcknowledgement(_state:{message:string;accepted:boolean},_form:FormData):Promise<{message:string;accepted:boolean}>{
 const account=await currentAccount();if(!account?.roles.includes("applicant"))return {message:"Applicant access required.",accepted:false};
 const submission=await ownSubmission(account.id);if(!submission)return {message:"No saved submission was found.",accepted:false};
 const accepted=await sendSubmissionEmail(account.email,submission.reference,submission.submitted_at);
 return {message:accepted?"Acknowledgement accepted by the email service. Check your inbox and spam folder.":"The email service could not accept the acknowledgement. Your application remains submitted.",accepted};
}
