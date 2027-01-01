"use server";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {revalidatePath} from "next/cache";
export type BatchAssessmentState={status:"idle"|"saved"|"error";message:string};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function saveDocumentAssessments(_previous:BatchAssessmentState,form:FormData):Promise<BatchAssessmentState>{
 const fail=(message:string):BatchAssessmentState=>({status:"error",message});
 if(process.env.NIMENA_V2_ENABLED!=="true"||!await currentAccount())return fail("Sign in again before saving assessments.");
 const id=String(form.get("case_id")||""),version=Number(form.get("version"));
 if(!uuid.test(id)||!Number.isSafeInteger(version)||version<1||form.get("conflict_free")!=="on")return fail("Confirm the review declaration before saving.");
 let raw:unknown;try{raw=JSON.parse(String(form.get("assessments")||""));}catch{return fail("Invalid assessment data.");}
 if(!Array.isArray(raw)||raw.length<1||raw.length>100)return fail("Select between 1 and 100 completed assessments.");
 const seen=new Set<string>(),rows:{evidence_id:string;outcome:string;note:string}[]=[];
 for(const row of raw){
  if(!row||typeof row!=="object"||typeof row.evidence_id!=="string"||!uuid.test(row.evidence_id)||seen.has(row.evidence_id)||!["accepted_for_test","needs_information"].includes(row.outcome)||typeof row.note!=="string"||row.note.trim().length<3||row.note.trim().length>2000)return fail("Each selected assessment requires a valid outcome and notes.");
  seen.add(row.evidence_id);rows.push({evidence_id:row.evidence_id,outcome:row.outcome,note:row.note.trim()});
 }
 const r=await workflowRequest("rpc/v2_assess_test_documents",{p_case:id,p_version:version,p_assessments:rows,p_conflict_free:true});
 if(!r?.ok)return fail("Assessments could not be confirmed. Your entries remain here. Check your assignment and the current application stage before retrying.");
 const count:unknown=await r.json().catch(()=>null);
 if(count!==rows.length){revalidatePath("/account");return fail("The response could not be confirmed. Review the saved outcomes before retrying.");}
 revalidatePath("/account");
 return {status:"saved",message:count+" document assessment"+(count===1?"":"s")+" saved successfully."};
}
