import {timingSafeEqual} from "node:crypto";
export const runtime="nodejs";
export const dynamic="force-dynamic";
const headers={"Cache-Control":"private, no-store","Referrer-Policy":"no-referrer","X-Robots-Tag":"noindex, nofollow"};
const missing=()=>new Response("Tester access link unavailable or expired.",{status:404,headers});
export async function GET(_request:Request,{params}:{params:Promise<{code:string}>}){
 try{
  const {code}=await params;
  if(!/^[A-Za-z0-9_-]{16}$/.test(code)||!process.env.NIMENA_TEST_SHARE_V1)return missing();
  const s=JSON.parse(process.env.NIMENA_TEST_SHARE_V1);
  if(typeof s.code!=="string"||!Number.isSafeInteger(s.expires)||Date.now()>=s.expires*1000||typeof s.bypass!=="string"||!/^[A-Za-z0-9_-]{20,100}$/.test(s.bypass))return missing();
  const a=Buffer.from(code),b=Buffer.from(s.code);
  if(a.length!==b.length||!timingSafeEqual(a,b))return missing();
  const url=new URL("https://nimena-membership-portal-git-stag-f78517-marseldokubos-projects.vercel.app/");
  url.searchParams.set("x-vercel-protection-bypass",s.bypass);
  url.searchParams.set("x-vercel-set-bypass-cookie","true");
  return new Response(null,{status:307,headers:{...headers,Location:url.toString()}});
 }catch{return missing();}
}
