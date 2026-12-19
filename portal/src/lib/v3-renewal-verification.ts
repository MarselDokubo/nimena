import "server-only";
export const v3RenewalReference=/^NIMV3REN-[a-f0-9]{32}$/;
export async function verifyV3Renewal(reference:string):Promise<string>{
 const key=process.env.PAYSTACK_SECRET_KEY,url=process.env.NEXT_PUBLIC_SUPABASE_URL,secret=process.env.SUPABASE_SECRET_KEY;
 if(!v3RenewalReference.test(reference)||!key?.startsWith("sk_test_")||url!=="https://ofsnlymotwxncsedxdbg.supabase.co"||!secret||process.env.VERCEL_ENV!=="production")return "unavailable";
 try{
 const r=await fetch("https://api.paystack.co/transaction/verify/"+encodeURIComponent(reference),{headers:{Authorization:"Bearer "+key},cache:"no-store",redirect:"error",signal:AbortSignal.timeout(10000)});
 const j=await r.json(),d=j.data;
 if(!r.ok||j.status!==true||d?.reference!==reference||d.domain!=="test"||!Number.isSafeInteger(d.amount)||d.amount<=0||!["NGN","USD"].includes(d.currency)||typeof d.customer?.email!=="string"||!/^\d+$/.test(String(d.id)))return "unavailable";
 if(!["success","reversed","failed","abandoned"].includes(d.status))return "pending";
 if(d.status==="success"&&typeof d.paid_at!=="string")return "unavailable";
 const saved=await fetch(url+"/rest/v1/rpc/v3_renewal_test_record",{method:"POST",headers:{apikey:secret,...(!secret.startsWith("sb_secret_")?{Authorization:"Bearer "+secret}:{}),"Content-Type":"application/json"},body:JSON.stringify({p_reference:reference,p_provider_id:String(d.id),p_amount:d.amount,p_currency:d.currency,p_domain:d.domain,p_status:d.status,p_email:d.customer.email,p_paid_at:d.paid_at||null}),cache:"no-store",redirect:"error",signal:AbortSignal.timeout(8000)});
 return saved.ok&&await saved.json()===true?(d.status==="success"?"verified":d.status):"unavailable";
 }catch{return "unavailable";}
}
