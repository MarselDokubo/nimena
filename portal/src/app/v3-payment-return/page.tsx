import {Brand} from "@/components/brand";
import {v3TestReference,verifyV3Provider} from "@/lib/v3-provider-verification";
export const dynamic="force-dynamic";
export const runtime="nodejs";
export const maxDuration=30;
export default async function PaymentReturn({searchParams}:{searchParams:Promise<{reference?:string;trxref?:string}>}){
 const query=await searchParams,ref=query.reference||query.trxref||"";
 const state=typeof ref==="string"&&v3TestReference.test(ref)?await verifyV3Provider(ref):"unavailable";
 const message=state==="verified"?"Your sandbox payment has been independently verified. Your application record has been updated.":state==="failed"||state==="abandoned"?"The transaction did not complete. Return to the application to check the outstanding fee.":state==="reversed"?"The transaction was reversed. Return to the application for reconciliation.":"Payment confirmation is pending. Return to the application and check transaction status before retrying.";
 return <main className="nw" style={{maxWidth:680,margin:"64px auto",padding:24}}><section className="nw-card" style={{padding:28}}><div style={{background:"#0b2949",padding:18,borderRadius:8,color:"white"}}><Brand showNse={false}/></div><h1>Payment confirmation</h1><p role="status">{message}</p><p>Sandbox transactions only — no actual funds are collected.</p><a className="nw-primary" href="https://nimena-membership-portal-git-stag-f78517-marseldokubos-projects.vercel.app/account?workspace=revised">Return to NIMENA Member Services</a></section></main>;
}
