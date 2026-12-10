import { signIn } from "./auth-actions";
import {authEmailEnabled,registrationConfig} from "@/lib/v2-auth-config";
import { authConfig, currentAccount } from "@/lib/account-session";
import { redirect } from "next/navigation";
import { Brand } from "@/components/brand";
import { Icon } from "@/components/icon";

export const dynamic = "force-dynamic";

export default async function PortalEntry({ searchParams }: { searchParams: Promise<{ error?: string;notice?:string }> }) {
  if (await currentAccount()) redirect("/account");
  const configured = Boolean(authConfig());
  const { error,notice } = await searchParams;
  return (
    <main className="member-entry">
      <section className="member-entry__intro" aria-labelledby="member-welcome">
        <div className="member-entry__brand"><Brand subtitle="Member services" showNse={false} /></div>
        <div className="member-entry__photo" aria-hidden="true" />
        <div className="member-entry__copy">
          <h1 id="member-welcome">Your membership.<br />Your professional journey.</h1>
          <p>Manage your membership, develop your expertise and stay connected to the maritime engineering community.</p>
          <a className="member-entry__credit" href="https://commons.wikimedia.org/wiki/File:Oil_tanker_deck.jpg" target="_blank" rel="noreferrer">Deck photograph: Hervé Cozanet · CC BY-SA 3.0</a>
        </div>
      </section>
      <section className="member-entry__access" aria-labelledby="member-access">
        <div className="member-entry__inner">
          <h2 id="member-access">Welcome back</h2>
          <p className="member-entry__lead">Sign in to your NIMENA account.</p>
          <form className="member-login" action={signIn} aria-describedby="login-notice">
            <label htmlFor="member-email">Email address</label>
            <input id="member-email" type="email" placeholder="Enter your email address" autoComplete="email" name="email" required maxLength={254} disabled={!configured} />
            <label htmlFor="member-password">Password</label>
            <input id="member-password" type="password" placeholder="Enter your password" autoComplete="current-password" name="password" required maxLength={1024} disabled={!configured} />
            <button type="submit" disabled={!configured}>Sign in <Icon name="arrow" /></button>
          </form>
          {notice&&<p role="status">{notice==="password_reset"?"Password updated. Sign in again with your new password.":notice==="registration_confirmed"?"Email confirmed. Sign in to your controlled test account.":notice==="registration_review"?"Email verified. Contact the Secretariat if your account is not yet enrolled.":""}</p>}{authEmailEnabled()&&<p className="member-login__verify" style={{textAlign:"right"}}><a href="/auth/access?mode=recovery">Forgot password?</a></p>}{error && <p role="alert" style={{color:"#a32d2d",fontSize:".9rem"}}>{error === "unavailable" ? "Sign-in is temporarily unavailable." : "Unable to sign in. Check your credentials and email verification."}</p>}
          <p className="member-entry__notice" id="login-notice"><Icon name="shield" /> <span>Controlled testing only. Do not submit real supporting documents or make real payments.</span></p>
          <div className="member-entry__apply">
            <span>Don&apos;t have an account?</span>
            {registrationConfig()?<a href="/auth/access?mode=signup">Create an account <Icon name="arrow" /></a>:<a href="/auth/access?mode=signup">Registration information <Icon name="arrow" /></a>}
          </div>
          
          <div className="member-entry__links">
            <a href="/membership">Membership information</a>
            <a href="/privacy">Privacy notice</a>
            <a href="https://nimena.org.ng/">Main website</a>
            <a href="https://nimenajournals.com/">Research and journals</a>
          </div>
        </div>
      </section>
      <style>{`
        .member-entry { min-height:100vh; min-height:100svh; display:grid; grid-template-columns:minmax(0,46%) minmax(0,54%); background:#f4f7f9; color:#152f4b; }
        .member-entry__intro { min-height:100%; position:relative; isolation:isolate; display:flex; flex-direction:column; justify-content:space-between; overflow:hidden; background:#102e50; color:white; padding:clamp(30px,4.4vw,76px); }
        .member-entry__photo { position:absolute; inset:0; z-index:-1; background:linear-gradient(180deg,rgba(7,28,53,.77) 0%,rgba(7,28,53,.08) 30%,rgba(7,28,53,.15) 47%,rgba(7,28,53,.92) 84%,#0b2849 100%),url('https://upload.wikimedia.org/wikipedia/commons/8/87/Oil_tanker_deck.jpg') center 48% / cover no-repeat; }
        .member-entry__brand { align-self:flex-start; }
        .member-entry__brand .brand__copy small { color:#e1eaf3; letter-spacing:0; font-size:.85rem; }
        .member-entry__copy { max-width:530px; margin-top:220px; padding-bottom:clamp(12px,3vh,34px); }
        .member-entry__copy h1 { font-size:clamp(2rem,3.1vw,3.35rem); font-weight:500; line-height:1.15; letter-spacing:-.035em; margin:0 0 20px; text-transform:none; }
        .member-entry__credit { display:inline-block; margin-top:18px; font-size:.68rem; color:#d5e2ef; text-decoration:underline; }
        .member-entry__copy p { margin:0; max-width:440px; font-size:clamp(.98rem,1.15vw,1.12rem); line-height:1.65; color:#e1eaf3; }
        .member-entry__access { display:grid; place-items:center; padding:40px clamp(26px,6vw,100px); }
        .member-entry__inner { width:min(100%,520px); }
        .member-entry__inner h2 { margin:0 0 8px; color:#102e50; font-size:clamp(1.9rem,2.6vw,2.65rem); font-weight:600; line-height:1.18; letter-spacing:-.035em; text-transform:none; }
        .member-entry__lead { margin:0 0 26px; color:#50677b; font-size:.98rem; }
        .member-entry__options { display:grid; gap:10px; }
        .member-entry__card { display:grid; grid-template-columns:46px minmax(0,1fr) 20px; align-items:center; gap:15px; padding:15px 17px; min-height:80px; border:1px solid #dbe4eb; border-radius:7px; background:#fff; transition:background .18s,border-color .18s,box-shadow .18s; }
        .member-entry__card:hover { border-color:#9cb4c8; background:#fbfdff; box-shadow:0 5px 18px rgba(16,46,80,.07); }
        .member-entry__card:focus-visible,.member-entry__apply a:focus-visible,.member-entry__links a:focus-visible { outline:3px solid #e66a28; outline-offset:3px; }
        .member-entry__icon { display:grid; place-items:center; width:46px; height:46px; background:#edf3f8; color:#153e68; border-radius:6px; }
        .member-entry__icon svg { width:22px; height:22px; }
        .member-entry__label { display:grid; gap:4px; min-width:0; }
        .member-entry__label strong { font-size:.98rem; font-weight:600; color:#153650; }
        .member-entry__label small { font-size:.83rem; line-height:1.45; color:#50677b; }
        .member-entry__arrow { color:#b84a18; width:19px; height:19px; }
        .member-entry__apply { margin-top:22px; display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:12px; }
        .member-entry__apply > span { font-size:.9rem; color:#50677b; }
        .member-entry__apply a { display:inline-flex; align-items:center; justify-content:center; gap:10px; padding:12px 18px; min-height:46px; background:#12395f; color:white; border-radius:5px; font-size:.88rem; font-weight:600; transition:background .18s; }
        .member-entry__apply a:hover { background:#092747; }
        .member-entry__apply svg { width:17px; height:17px; }
        .member-entry__notice { display:flex; align-items:flex-start; gap:9px; margin:24px 0 0; padding-top:17px; border-top:1px solid #dbe4eb; color:#546b7d; font-size:.78rem; line-height:1.5; }
        .member-entry__notice svg { width:17px; height:17px; flex:none; margin-top:1px; }
        .member-entry__links { display:flex; flex-wrap:wrap; gap:20px; margin-top:17px; font-size:.8rem; color:#294e70; }
        .member-entry__links a:hover { text-decoration:underline; }
        .member-login { display:grid; gap:10px; }
        .member-login label { color:#153650; font-size:.91rem; font-weight:600; }
        .member-login input { width:100%; min-height:52px; border:1px solid #cddbe5; border-radius:5px; background:white; padding:12px 15px; color:#153650; font:inherit; font-size:.95rem; margin-bottom:10px; }
        .member-login input:disabled { opacity:1; cursor:not-allowed; }
        .member-login input::placeholder { color:#64778a; }
        .member-login button { display:flex; align-items:center; justify-content:center; gap:12px; min-height:51px; background:#12395f; color:white; border:0; border-radius:5px; font-weight:600; margin-top:5px; }
        .member-login button:disabled { opacity:.65; cursor:not-allowed; }
        .member-login button svg { width:18px; height:18px; }
        .member-login__verify { margin-top:22px; font-size:.9rem; color:#234e79; }
        .member-login__verify a:hover { text-decoration:underline; }
        @media (max-width:900px) { .member-entry { grid-template-columns:1fr; } .member-entry__intro { min-height:440px; padding:32px; } .member-entry__copy { margin-top:150px; padding-bottom:0; } .member-entry__photo { background-position:center,center 38%; } .member-entry__access { padding:40px 24px 48px; } }
        @media (max-width:480px) { .member-entry__intro { min-height:390px; padding:24px; } .member-entry__copy { margin-top:130px; } .member-entry__copy h1 { font-size:2rem; margin-bottom:12px; } .member-entry__card { padding:12px; gap:11px; grid-template-columns:40px minmax(0,1fr) 17px; } .member-entry__icon { width:40px; height:40px; } .member-entry__apply { align-items:stretch; flex-direction:column; } .member-entry__apply a { width:100%; } }
        @media (prefers-reduced-motion:reduce) { .member-entry__card,.member-entry__apply a { transition:none; } }
      `}</style>
    </main>
  );
}
