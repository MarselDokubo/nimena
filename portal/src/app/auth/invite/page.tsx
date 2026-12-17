import {MemberAccessLayout} from "@/components/member-access-layout";
import {inviteConfig} from "@/lib/v2-auth-config";
import {InviteForm} from "./invite-form";
export const dynamic="force-dynamic";
export const metadata={title:"Activate your NIMENA test account",robots:{index:false,follow:false},referrer:"no-referrer" as const};
export default async function Page({searchParams}:{searchParams:Promise<{sent?:string;error?:string}>}){
 const q=await searchParams,c=inviteConfig();
 return <MemberAccessLayout><a href="/">← Sign in</a><h2>Activate your invited account</h2><p>Controlled test only. Your administrator does not know or set your password.</p>{q.sent?<p role="status">Check your invited email address for a verification link. Open it in this same browser. Once confirmed, sign in with your chosen password.</p>:!c?<p>Invitation activation is not currently enabled. Contact the administrator.</p>:<InviteForm privacy={c.privacyUrl} error={!!q.error}/>}</MemberAccessLayout>;
}
