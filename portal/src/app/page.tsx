import {AuthSubmitButton} from "@/components/auth-submit-button";
import { signIn } from "./auth-actions";
import {authEmailEnabled,registrationConfig} from "@/lib/v2-auth-config";
import { authConfig, currentAccount } from "@/lib/account-session";
import { redirect } from "next/navigation";
import {MemberAccessLayout} from "@/components/member-access-layout";
import { Icon } from "@/components/icon";

export const dynamic = "force-dynamic";

export default async function PortalEntry({ searchParams }: { searchParams: Promise<{ error?: string;notice?:string }> }) {
  if (await currentAccount()) redirect("/account");
  const configured = Boolean(authConfig());
  const { error,notice } = await searchParams;
  return <MemberAccessLayout>
          <h2 id="member-access">Welcome back</h2>
          <p className="member-entry__lead">Sign in to your NIMENA account.</p>
          <form className="member-login" action={signIn} aria-describedby="login-notice">
            <label htmlFor="member-email">Email address</label>
            <input id="member-email" type="email" placeholder="Enter your email address" autoComplete="email" name="email" required maxLength={254} disabled={!configured} />
            <label htmlFor="member-password">Password</label>
            <input id="member-password" type="password" placeholder="Enter your password" autoComplete="current-password" name="password" required maxLength={1024} disabled={!configured} />
            <AuthSubmitButton label="Sign in" pendingLabel="Signing in…" disabled={!configured}/>
          </form>
          {notice&&<p role="status">{notice==="password_reset"?"Password updated. Sign in again with your new password.":notice==="registration_confirmed"?"Email confirmed. Sign in to your account.":notice==="registration_review"?"Email verified. Contact the Secretariat if your account is not yet enrolled.":""}</p>}{authEmailEnabled()&&<p className="member-login__verify" style={{textAlign:"right"}}><a href="/auth/access?mode=recovery">Forgot password?</a></p>}{error && <p role="alert" style={{color:"#a32d2d",fontSize:".9rem"}}>{error === "unavailable" ? "Sign-in is temporarily unavailable." : "Unable to sign in. Check your credentials and email verification."}</p>}
          <p className="member-entry__notice" id="login-notice"><Icon name="shield" /> <span>Preview environment · Use fictional supporting documents and sandbox payments only.</span></p>
          <div className="member-entry__apply">
            <span>Don&apos;t have an account?</span>
            {registrationConfig()?<a href="/auth/access?mode=signup">Apply for Membership <Icon name="arrow" /></a>:process.env.VERCEL_ENV==="preview"&&process.env.NIMENA_V3_ISOLATED==="true"?<a href="/auth/invite">Activate an invited account <Icon name="arrow" /></a>:<a href="/auth/access?mode=signup">Registration information <Icon name="arrow" /></a>}
          </div>
          
          {process.env.VERCEL_ENV==="preview"&&process.env.NIMENA_V3_ISOLATED==="true"&&<p className="member-login__verify"><a href="/auth/invite">Activate an invited account</a></p>}
          <div className="member-entry__links">
            <a href="/membership">Membership information</a>
            <a href="/privacy">Privacy notice</a>
            <a href="https://nimena.org.ng/">Main website</a>
            <a href="https://nimenajournals.com/">Research and journals</a>
          </div>

</MemberAccessLayout>;
}
