import {timingSafeEqual} from "node:crypto";
import {deliverV2Mail,deliverV2RenewalMail} from "@/lib/v2-mail";
import {deliverV3LifecycleMail} from "@/lib/v3-lifecycle-mail";
export const runtime="nodejs";
export const maxDuration=30;
export async function POST(request:Request){
 const secret=process.env.NIMENA_MAIL_SCHEDULER_SECRET;
 const supplied=request.headers.get("authorization")??"";
 if(!secret||secret.length<32)return new Response(null,{status:503});
 const expected=Buffer.from("Bearer "+secret),actual=Buffer.from(supplied);
 if(expected.length!==actual.length||!timingSafeEqual(expected,actual))return new Response(null,{status:401});
 if((process.env.NIMENA_V2_ENABLED!=="true"&&process.env.NIMENA_V3_LIFECYCLE_MAIL_ENABLED!=="true")||!process.env.SUPABASE_SECRET_KEY||!process.env.RESEND_API_KEY||!process.env.NIMENA_EMAIL_FROM)return new Response(null,{status:503});
 await Promise.all([deliverV2Mail(),deliverV2RenewalMail(),deliverV3LifecycleMail()]);
 return new Response(null,{status:204});
}
