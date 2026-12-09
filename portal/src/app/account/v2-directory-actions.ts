"use server";
import {redirect} from "next/navigation";
import {currentAccount} from "@/lib/account-session";
import {workflowRequest} from "@/lib/application-workflow";
export async function setSponsorAvailability(form:FormData){
 const back="/account?workspace=v2&view=sponsors&result=";
 const account=await currentAccount();
 if(process.env.NIMENA_V2_ENABLED!=="true"||!account)redirect("/");
 const available=form.get("available");
 if(available!=="true"&&available!=="false")redirect(back+"invalid");
 const consent=form.get("consent")==="on";
 if(available==="true"&&!consent)redirect(back+"invalid");
 const r=await workflowRequest("rpc/v2_set_directory_availability",{p_available:available==="true",p_consent:consent});
 redirect(back+(r?.ok?"directory_saved":"directory_blocked"));
}
