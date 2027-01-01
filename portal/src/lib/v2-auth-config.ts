import "server-only";
const preview=process.env.VERCEL_ENV==="preview"&&process.env.NIMENA_V3_ISOLATED==="true";
const configuredPreviewOrigin=process.env.NIMENA_V3_AUTH_ORIGIN||"";
const previewOriginValid=/^https:\/\/nimena-membership-portal-[a-z0-9-]+-marseldokubos-projects\.vercel\.app$/.test(configuredPreviewOrigin);
export const authOrigin=preview&&previewOriginValid?configuredPreviewOrigin:"https://nimena-membership-portal.vercel.app";
export const pkceCookie="__Host-nimena-auth-flow",recoveryCookie="__Host-nimena-recovery";
export const secureAuthCookie={httpOnly:true,secure:true,sameSite:"lax" as const,path:"/"};
export function authEmailEnabled(){return preview?previewOriginValid&&process.env.NIMENA_V3_AUTH_EMAIL_ENABLED==="true":process.env.NIMENA_AUTH_EMAIL_ENABLED==="true";}
export function registrationConfig(){
 const url=process.env.NIMENA_PRIVACY_NOTICE_URL,version=process.env.NIMENA_PRIVACY_NOTICE_VERSION;
 if(preview)return authEmailEnabled()?{url:authOrigin+"/privacy",version:"test-2026-12-10"}:null;
 if(!authEmailEnabled()||process.env.NIMENA_PUBLIC_TEST_REGISTRATION!=="true"||!url||!version||! /^[A-Za-z0-9._-]{3,100}$/.test(version))return null;
 try{const u=new URL(url);if(u.protocol!=="https:"||u.username||u.password||u.hash||u.search)return null;
 if(u.origin===authOrigin&&u.pathname==="/privacy"&&version==="test-2026-12-10")return {url:u.href,version};
 if(!(u.hostname==="nimena.org.ng"||u.hostname==="www.nimena.org.ng"))return null;return {url:u.href,version};}catch{return null;}
}

export function inviteConfig(){return preview&&authEmailEnabled()?{origin:authOrigin,privacyUrl:authOrigin+"/privacy"}:null;}
