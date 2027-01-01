"use server";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
import {redirect} from "next/navigation";
import {deliverV2Mail} from "@/lib/v2-mail";
import {v2Files} from "./v2-evidence-actions";
import {testDocumentsReady} from "@/lib/v2-test-intake";
import {academicFields,canonicalAcademicValue} from "@/lib/academic-catalog";
import {backgroundSchemas,validateBackground,validDate} from "@/lib/application-background";
import type {BackgroundKey} from "@/lib/application-background";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const allowed=new Set(["student","graduate","associate","corporate","fellow"]);
function field(form:FormData,key:string,max=2000){return String(form.get(key)||"").trim().slice(0,max);}
export async function v2Action(form:FormData){
 if(process.env.NIMENA_V2_ENABLED!=="true"||!(await currentAccount())) redirect("/");
 const op=field(form,"operation",30),id=field(form,"case_id",36),version=Number(form.get("version"));
 const snapshot={full_name:field(form,"full_name",200),telephone:field(form,"telephone",80),qualifications:field(form,"qualifications",8000),experience:field(form,"experience",8000),contributions:field(form,"contributions",8000)};
 let name:string,body:Record<string,unknown>;
 if(op==="prepare_final_list"){
 const ids=form.getAll("list_case").map(String);const back="/account?workspace=v2&view=office-council";
 if(!ids.length||ids.length>100||ids.some(x=>!uuid.test(x)))redirect(back+"&result=invalid");
 const r=await workflowRequest("rpc/v2_prepare_test_final_list",{p_cases:ids,p_conflict_free:form.get("conflict_free")==="on"});
 if(r?.ok)await deliverV2Mail();
 redirect(back+"&result="+(r?.ok?"list_prepared":"list_blocked"));
 }
 if(op==="read_notification"){
 const nid=field(form,"notification_id",36);if(!uuid.test(nid))redirect("/account?workspace=v2&result=invalid");name="v2_read_notification";body={p_id:nid};
 }else if(op==="create"){
 const grade=field(form,"grade",30),route=field(form,"route",80);
 if(!allowed.has(grade)||!route)redirect("/account?workspace=v2&result=invalid");
 name="v2_create_draft";body={p_grade:grade,p_route:route,p_snapshot:{...snapshot,completed_sections:["grade"]}};
 }else{
 if(!uuid.test(id)||!Number.isInteger(version)||version<1)redirect("/account?workspace=v2&result=invalid");
 if(op==="assess_document"||op==="complete_screening"){
 const back="/account?workspace=v2&view=office-secretariat&case="+id;
 let r:Response|null;
 if(op==="assess_document"){
 const evidence=field(form,"evidence_id",36),outcome=field(form,"outcome",40);
 if(!uuid.test(evidence)||!["accepted_for_test","needs_information"].includes(outcome))redirect(back+"&result=invalid#supporting-documents");
 r=await workflowRequest("rpc/v2_assess_test_document",{p_case:id,p_version:version,p_evidence:evidence,p_outcome:outcome,p_note:field(form,"note"),p_conflict_free:form.get("conflict_free")==="on"});
 redirect(back+"&result="+(r?.ok?"document_assessed":"blocked")+"#supporting-documents");
 }
 r=await workflowRequest("rpc/v2_complete_test_screening",{p_case:id,p_version:version,p_complete:form.get("complete")==="on",p_route_checked:form.get("route_checked")==="on",p_note:field(form,"note"),p_conflict_free:form.get("conflict_free")==="on"});
 if(r?.ok)await deliverV2Mail();
 redirect(back+"&result="+(r?.ok?"forwarded":"blocked")+"#screening-decision");
 }
 if(op==="open_correction"){
 const r=await workflowRequest("rpc/v2_open_correction",{p_case:id,p_version:version});
 redirect("/account?workspace=v2&case="+id+"&section="+(r?.ok?"personal":"review")+"&result="+(r?.ok?"correction_opened":"blocked"));
 }
 if(op==="approve_test_list"){
 const lid=field(form,"list_id",36),lv=Number(form.get("list_version"));
 const back="/account?workspace=v2&view=office-council_chair&case="+id;
 if(!uuid.test(lid)||!Number.isInteger(lv)||lv<1)redirect(back+"&result=invalid");
 const r=await workflowRequest("rpc/v2_approve_test_list",{p_list:lid,p_version:lv,p_note:field(form,"note"),p_conflict_free:form.get("conflict_free")==="on"});
 if(r?.ok)await deliverV2Mail();
 redirect(back+"&result="+(r?.ok?"list_approved":"blocked")+"#final-list");
 }
 if(op==="record_collective"||op==="forward_collective"||op==="record_council"){
 const back="/account?workspace=v2&view=office-"+(op==="record_council"?"council":field(form,"office",40)==="board"?"board":"committee")+"&case="+id;
 let r:Response|null;
 if(op==="record_collective"||op==="record_council"){
 const record:Record<string,unknown>={};
 for(const k of ["meeting_reference","resolution_reference","meeting_date","evidence_reference","governance_reference","outcome","conditions","note","payer_reference","funding_reference"])record[k]=field(form,k,k==="note"||k==="conditions"?2000:k==="payer_reference"||k==="funding_reference"?500:300);
 for(const k of ["participants","votes_for","votes_against","abstentions","recusals"]){const raw=field(form,k,8);if(!/^\d+$/.test(raw))redirect(back+"&result=invalid#collective-review");record[k]=Number(raw);}
 for(const k of ["quorum_confirmed","participation_confirmed","test_only_confirmed"])record[k]=form.get(k)==="on";
 r=await workflowRequest(op==="record_council"?"rpc/v2_record_test_council":"rpc/v2_record_collective_test",{p_case:id,p_version:version,p_record:record,p_conflict_free:form.get("conflict_free")==="on"});
 if(r?.ok&&op==="record_council")await deliverV2Mail();
 redirect(back+"&result="+(r?.ok?(op==="record_council"?"council_saved":"collective_saved"):"blocked")+"#collective-review");
 }
 r=await workflowRequest("rpc/v2_forward_collective_test",{p_case:id,p_version:version,p_note:field(form,"note"),p_conflict_free:form.get("conflict_free")==="on"});
 if(r?.ok)await deliverV2Mail();
 redirect(back+"&result="+(r?.ok?"collective_forwarded":"chair_blocked")+"#collective-review");
 }
 if(op==="test_finance"||op==="activate_test_member"){
 const back="/account?workspace=v2&view=office-"+(op==="test_finance"?"finance":"secretariat")+"&case="+id;
 let r:Response|null;
 if(op==="test_finance")r=await workflowRequest("rpc/v2_confirm_test_finance",{p_case:id,p_version:version,p_no_real_payment:form.get("no_real_payment")==="on",p_note:field(form,"note"),p_conflict_free:form.get("conflict_free")==="on"});
 else r=await workflowRequest("rpc/v2_activate_test_member",{p_case:id,p_version:version,p_date:field(form,"effective_date",10),p_conditions_checked:form.get("conditions_checked")==="on",p_note:field(form,"note"),p_conflict_free:form.get("conflict_free")==="on"});
 if(r?.ok&&op==="activate_test_member")await deliverV2Mail();
 redirect(back+"&result="+(r?.ok?(op==="test_finance"?"finance_cleared":"test_activated"):"blocked"));
 }
 if(op==="change_route"){
 const grade=field(form,"grade",30),route=field(form,"route",80);
 const back="/account?workspace=v2&case="+id+"&section=grade";
 if(!allowed.has(grade)||!route)redirect(back+"&result=invalid");
 const response=await workflowRequest("rpc/v2_change_draft_route",{p_case:id,p_version:version,p_grade:grade,p_route:route});
 redirect(response?.ok?"/account?workspace=v2&case="+id+"&result=route_changed":back+"&result=blocked");
 }
 if(op==="discard"){const r=await workflowRequest("rpc/v2_discard_draft",{p_case:id,p_version:version});redirect("/account?workspace=v2&view=applications&result="+(r?.ok?"discarded":"blocked"));}
 if(op==="save"){
 const section=field(form,"section",40);
 const result=await workflowRequest("rpc/v2_dashboard",{});
 if(!result?.ok)redirect("/account?workspace=v2&result=blocked");
 const data=await result.json();
 const draft=data.own_cases?.find((x:{id:string;stage:string;version:number})=>x.id===id&&x.stage==="draft"&&x.version===version);
 if(!draft)redirect("/account?workspace=v2&result=blocked");
 const old:Record<string,unknown>=draft.snapshot||{};
 const completed=Array.isArray(old.completed_sections)?old.completed_sections.filter((x:unknown)=>typeof x==="string"):[];
 const invalid=()=>redirect("/account?workspace=v2&case="+id+"&section="+encodeURIComponent(section)+"&result=invalid");
 let patch:Record<string,unknown>={};
 if(section==="personal"){
 const profile:Record<string,string>={};
 for(const [k,max] of Object.entries({surname:75,other_names:74,address:1000,birth_date:10,sex:40,origin:100,residence:100})){const v=field(form,k,max);if(!v)invalid();profile[k]=v;}
 if(!validDate(profile.birth_date)||!["Male","Female","Prefer not to say"].includes(profile.sex)||!snapshot.telephone)invalid();
 patch={personal_profile:profile,telephone:snapshot.telephone,full_name:profile.other_names+" "+profile.surname};
 }else if(section==="qualifications"||section==="experience"){
 const key=section==="qualifications"?"qualification_records":"experience_records";
 let rows:unknown;try{rows=JSON.parse(String(form.get(key)||""))}catch{invalid();}
 if(!Array.isArray(rows)||rows.length>30)invalid();
 const cleaned:Record<string,unknown>[]=[];
 for(const row of rows as Record<string,unknown>[]){
 if(!row||typeof row!=="object")invalid();
 const limits=section==="qualifications"?{institution:200,qualification:150,discipline:150,status:20,award_year:4}:{employer:200,position:150,practice_type:40,start_date:10,end_date:10,responsibilities:1500,projects:1000};
 const record:Record<string,unknown>={};
 for(const [k,max] of Object.entries(limits)){const v=row[k];if(typeof v!=="string"||v.length>max)invalid();record[k]=String(v).trim();}
 if(section==="qualifications"){
 if(!record.institution||!record.qualification||!record.discipline||!["awarded","in_progress"].includes(String(record.status)))invalid();
 const review:string[]=[];
 for(const k of academicFields){
 const canonical=canonicalAcademicValue(k,String(record[k]));
 if(canonical)record[k]=canonical;
 else{if(!Array.isArray(row.catalog_review_fields)||!row.catalog_review_fields.includes(k))invalid();review.push(k);}
 }
 record.catalog_review_fields=review;
 
 if(record.status==="awarded"&&(!/^\d{4}$/.test(String(record.award_year))||Number(record.award_year)<1900||Number(record.award_year)>new Date().getFullYear()))invalid();
 if(record.status==="in_progress")record.award_year="";
 }else{
 if(typeof row.current!=="boolean"||!record.employer||!record.position||!record.responsibilities||!["Shore-based","Seagoing","Offshore","Shipyard / dry dock","Internship / cadetship","Other"].includes(String(record.practice_type))||!validDate(String(record.start_date)))invalid();
 record.current=row.current;if(row.current)record.end_date="";else if(!validDate(String(record.end_date))||String(record.end_date)<String(record.start_date))invalid();
 }
 cleaned.push(record);
 }
 patch={[key]:cleaned,[section]:cleaned.length?JSON.stringify(cleaned):"None declared"};
 }else if(Object.hasOwn(backgroundSchemas,section)){
 if(["maritime","sea"].includes(section)&&!["GM2","CM3"].includes(draft.route))invalid();
 const k=section as BackgroundKey;const parsed=validateBackground(k,form.get("background_records"));if(parsed.error)invalid();patch={[backgroundSchemas[k].column]:parsed.records};
 }else if(section==="fellowship"){
 if(draft.route!=="F1")invalid();let records:unknown;try{records=JSON.parse(String(form.get("fellowship_records")||""))}catch{invalid();}if(!records||typeof records!=="object"||Array.isArray(records)||JSON.stringify(records).length>65000)invalid();patch={fellowship_records:records};
 }else if(section==="contributions"){patch={contributions:snapshot.contributions};}
 else if(section==="documents"){const files=await v2Files(id);if(!files?.some(f=>f.category==="passport")||!testDocumentsReady(draft.route,files||[]))invalid();}
 else {invalid();}
 const next={...old,...patch,completed_sections:[...new Set([...completed,section])]};
 name="v2_save_draft";body={p_case:id,p_version:version,p_snapshot:next};
 const saved=await workflowRequest("rpc/"+name,body);
 const steps=["personal","qualifications","experience","memberships","registrations",...(["GM2","CM3"].includes(draft.route)?["maritime","sea"]:[]),"contributions",...(draft.route==="F1"?["fellowship"]:[]),"documents","review"];
 redirect("/account?workspace=v2&case="+id+"&section="+(saved?.ok?steps[steps.indexOf(section)+1]||"review":section)+"&result="+(saved?.ok?"saved":"blocked"));
 }
 else if(op==="submit"){if(form.get("declaration")!=="on")redirect("/account?workspace=v2&result=invalid");name="v2_submit_draft";body={p_case:id,p_version:version,p_declaration:"I affirm that the information provided is complete and accurate."};}
 else if(op==="decision"){name="v2_decision";body={p_case:id,p_version:version,p_office:field(form,"office",40),p_action:field(form,"decision",40),p_note:field(form,"note"),p_conflict_free:form.get("conflict_free")==="on"};}
 else redirect("/account?workspace=v2&result=invalid");
 }
 const response=await workflowRequest("rpc/"+name,body);
 if(op==="create"&&response?.ok){const created=await response.json();if(typeof created==="string"&&uuid.test(created))redirect("/account?workspace=v2&case="+created+"&section=personal&result=saved");}
 if(response?.ok&&(op==="submit"||op==="decision")) await deliverV2Mail();
 if(op==="read_notification")redirect("/account?workspace=v2&view=notifications&result="+(response?.ok?"saved":"blocked"));
 if(op==="create"&&!response?.ok)redirect("/account?workspace=v2&view=new&result=blocked");
 if(op==="decision")redirect("/account?workspace=v2&view=office-"+encodeURIComponent(field(form,"office",40))+(form.get("return_detail")==="1"?"&case="+id:"")+"&result="+(response?.ok?"saved":"blocked"));
 if(op==="submit")redirect("/account?workspace=v2&case="+id+"&section=review&result="+(response?.ok?"application_submitted":"blocked"));
 redirect("/account?workspace=v2&result="+(response?.ok?"saved":"blocked"));
}
