"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function honoraryAction(form:FormData){
 const back="/account?workspace=v2&view=honorary&result=";
 if(process.env.NIMENA_V2_ENABLED!=="true"||!await currentAccount())redirect("/");
 const action=String(form.get("action")||""),id=String(form.get("id")||""),version=Number(form.get("version")||1),person=String(form.get("person")||""),pathway=String(form.get("pathway")||"");
 if(!["create","save","invite","submit","endorse"].includes(action)||(action!=="create"&&!uuid.test(id))||!Number.isSafeInteger(version)||version<1||(action==="invite"&&!uuid.test(person)))redirect(back+"invalid");
 const pkg:Record<string,string>={};
 for(const k of ["nominee_name","nominee_profile","nomination_letter","nimena_contribution","maritime_contribution","evidence_references","motion_text","motion_reference","motion_date"])pkg[k]=String(form.get(k)||"").trim();
 const attestation={relationship:String(form.get("relationship")||""),basis:String(form.get("basis")||""),reviewed_version:form.get("reviewed_version")==="on",conflict_free:form.get("conflict_free")==="on",not_nominee:form.get("not_nominee")==="on",supports:form.get("supports")==="on"};
 const r=await workflowRequest("rpc/v2_honorary_action",{p_action:action,p_id:id||null,p_version:version,p_pathway:pathway||null,p_package:pkg,p_person:person||null,p_attestation:attestation});
 redirect(back+(r?.ok?"honorary_saved":"honorary_blocked"));
}
