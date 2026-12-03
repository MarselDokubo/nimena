import Link from "next/link";
import { Brand } from "@/components/brand";
import { Icon } from "@/components/icon";

const workspaces = [
  { href: "/dashboard", icon: "card", title: "Member workspace", description: "Membership, payments, documents and CPD." },
  { href: "/secretariat", icon: "users", title: "Secretariat workspace", description: "Applications, approvals and member records." },
  { href: "/journals", icon: "book", title: "Journals and publishing", description: "AJOMENA, JBESED and editorial services." },
  { href: "/verify-member", icon: "shield", title: "Verify a member", description: "Check membership and professional standing." },
] as const;

export default function PortalEntry() {
  return (
    <main className="member-entry">
      <section className="member-entry__intro" aria-labelledby="member-welcome">
        <div className="member-entry__brand"><Brand subtitle="Member services" /></div>
        <div className="member-entry__photo" aria-hidden="true" />
        <div className="member-entry__copy">
          <h1 id="member-welcome">Your membership.<br />Your professional journey.</h1>
          <p>Manage your membership, grow professionally and connect with the maritime engineering community.</p>
        </div>
      </section>
      <section className="member-entry__access" aria-labelledby="member-access">
        <div className="member-entry__inner">
          <h2 id="member-access">Member access</h2>
          <p className="member-entry__lead">Access your membership and professional services.</p>
          <nav className="member-entry__options" aria-label="Member services">
            {workspaces.map((item) => (
              <Link className="member-entry__card" href={item.href} key={item.href}>
                <span className="member-entry__icon"><Icon name={item.icon} /></span>
                <span className="member-entry__label"><strong>{item.title}</strong><small>{item.description}</small></span>
                <Icon className="member-entry__arrow" name="arrow" />
              </Link>
            ))}
          </nav>
          <div className="member-entry__apply">
            <span>Not yet a member?</span>
            <Link href="/apply">Start an application <Icon name="arrow" /></Link>
          </div>
          <p className="member-entry__notice"><Icon name="shield" /> <span>Demonstration only. Please do not enter real personal or payment information.</span></p>
          <div className="member-entry__links">
            <a href="https://nimena.org.ng/">Main website</a>
            <a href="https://nimenajournals.com/">Research and journals</a>
          </div>
        </div>
      </section>
      <style>{`
        .member-entry { min-height:100vh; min-height:100svh; display:grid; grid-template-columns:minmax(0,1fr) minmax(0,1fr); padding:clamp(16px,2vw,36px); gap:clamp(16px,2vw,36px); background:#f6f8fa; color:#152f4b; }
        .member-entry__intro { min-height:clamp(650px,calc(100svh - 72px),1100px); position:relative; isolation:isolate; display:flex; flex-direction:column; justify-content:space-between; overflow:hidden; border-radius:12px; background:#102e50; color:white; padding:clamp(28px,3.2vw,62px); }
        .member-entry__photo { position:absolute; inset:0; z-index:-1; background:linear-gradient(180deg,rgba(7,28,53,.72) 0%,rgba(7,28,53,.03) 23%,rgba(7,28,53,.06) 44%,rgba(7,28,53,.86) 74%,#0b2849 100%),url('/media/research-practice.webp') center 35% / cover no-repeat; }
        .member-entry__brand { align-self:flex-start; }
        .member-entry__brand .brand__copy strong { letter-spacing:.09em; }
        .member-entry__brand .brand__copy small { color:#e1eaf3; letter-spacing:0; font-size:.85rem; }
        .member-entry__copy { max-width:580px; margin-top:220px; padding-bottom:clamp(6px,2vh,24px); }
        .member-entry__copy h1 { font-size:clamp(1.9rem,2.7vw,3rem); font-weight:500; line-height:1.18; letter-spacing:-.028em; margin:0 0 15px; text-transform:none; text-wrap:balance; }
        .member-entry__copy p { margin:0; max-width:440px; font-size:clamp(.95rem,1.05vw,1.08rem); line-height:1.65; color:#e1eaf3; }
        .member-entry__access { display:grid; place-items:center; padding:32px clamp(18px,4vw,74px); }
        .member-entry__inner { width:min(100%,560px); }
        .member-entry__inner h2 { margin:0 0 9px; color:#102e50; font-size:clamp(1.85rem,2.45vw,2.5rem); font-weight:600; line-height:1.2; letter-spacing:-.03em; text-transform:none; }
        .member-entry__lead { margin:0 0 28px; color:#50677b; font-size:1rem; }
        .member-entry__options { display:grid; gap:11px; }
        .member-entry__card { display:grid; grid-template-columns:48px minmax(0,1fr) 22px; align-items:center; gap:16px; padding:17px 20px; min-height:88px; border:1px solid #dae3ea; border-radius:8px; background:#fff; transition:background .18s,border-color .18s,box-shadow .18s,transform .18s; }
        .member-entry__card:hover { border-color:#9cb4c8; background:#fff; box-shadow:0 7px 22px rgba(16,46,80,.07); transform:translateY(-1px); }
        .member-entry__card:focus-visible,.member-entry__apply a:focus-visible,.member-entry__links a:focus-visible { outline:3px solid #e66a28; outline-offset:3px; }
        .member-entry__icon { display:grid; place-items:center; width:48px; height:48px; background:#edf3f8; color:#153e68; border-radius:7px; }
        .member-entry__icon svg { width:23px; height:23px; }
        .member-entry__label { display:grid; gap:4px; min-width:0; }
        .member-entry__label strong { font-size:1.02rem; font-weight:600; color:#153650; }
        .member-entry__label small { font-size:.87rem; line-height:1.45; color:#50677b; }
        .member-entry__arrow { color:#466784; width:19px; height:19px; transition:transform .18s,color .18s; }
        .member-entry__card:hover .member-entry__arrow { color:#b84a18; transform:translateX(3px); }
        .member-entry__apply { margin-top:24px; display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:12px; }
        .member-entry__apply > span { font-size:.92rem; color:#50677b; }
        .member-entry__apply a { display:inline-flex; align-items:center; justify-content:center; gap:12px; padding:13px 20px; min-height:48px; background:#12395f; color:white; border-radius:6px; font-size:.9rem; font-weight:600; transition:background .18s; }
        .member-entry__apply a:hover { background:#092747; }
        .member-entry__apply svg { width:17px; height:17px; }
        .member-entry__notice { display:flex; align-items:flex-start; gap:9px; margin:25px 0 0; padding-top:19px; border-top:1px solid #dbe4eb; color:#546b7d; font-size:.79rem; line-height:1.5; }
        .member-entry__notice svg { width:17px; height:17px; flex:none; margin-top:1px; }
        .member-entry__links { display:flex; flex-wrap:wrap; gap:20px; margin-top:15px; font-size:.83rem; color:#294e70; }
        .member-entry__links a:hover { text-decoration:underline; }
        @media (min-width:901px) and (max-height:820px) { .member-entry__intro { min-height:calc(100svh - 48px); } .member-entry__access { padding-top:18px; padding-bottom:18px; } .member-entry__card { min-height:76px; padding:12px 16px; } .member-entry__lead { margin-bottom:20px; } .member-entry__apply { margin-top:18px; } .member-entry__notice { margin-top:18px; padding-top:14px; } }
        @media (max-width:900px) { .member-entry { grid-template-columns:1fr; padding:16px; gap:0; } .member-entry__intro { min-height:440px; padding:32px; } .member-entry__copy { margin-top:150px; padding-bottom:0; } .member-entry__photo { background-position:center,center 38%; } .member-entry__access { padding:36px 16px 40px; } }
        @media (max-width:480px) { .member-entry { padding:10px; } .member-entry__intro { min-height:390px; padding:22px; border-radius:9px; } .member-entry__copy { margin-top:130px; } .member-entry__copy h1 { font-size:1.9rem; margin-bottom:12px; } .member-entry__card { padding:12px; gap:11px; grid-template-columns:40px minmax(0,1fr) 17px; min-height:76px; } .member-entry__icon { width:40px; height:40px; } .member-entry__apply { align-items:stretch; flex-direction:column; } .member-entry__apply a { width:100%; } }
        @media (prefers-reduced-motion:reduce) { .member-entry__card,.member-entry__arrow,.member-entry__apply a { transition:none; } .member-entry__card:hover,.member-entry__card:hover .member-entry__arrow { transform:none; } }
      `}</style>
    </main>
  );
}
