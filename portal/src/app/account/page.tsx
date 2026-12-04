import { redirect } from "next/navigation";
import { cookies } from "next/headers";
import { currentAccount,authConfig,sessionCookie } from "@/lib/account-session";
import { signOut } from "@/app/auth-actions";
import { Brand } from "@/components/brand";
import { saveDraft } from "./draft-actions";
import "./workspace.css";

export const dynamic = "force-dynamic";
type Draft = {full_name:string;telephone:string;qualification:string;experience:string;updated_at?:string};
const empty:Draft={full_name:"",telephone:"",qualification:"",experience:""};

export default async function AccountPage({searchParams}:{searchParams:Promise<{draft?:string}>}) {
 const account=await currentAccount();
 if(!account) redirect("/");
 const staff=account.roles.some(role=>["membership_officer","committee_reviewer","council_approver","finance_officer","system_admin"].includes(role));
 const applicant=account.roles.includes("applicant");
 const heading=staff?"Staff account":account.roles.includes("member")?"Member account":"Applicant workspace";
 const {draft:notice}=await searchParams;
 let draft=empty, exists=false, unavailable=false;
 if(applicant){
   const config=authConfig(), token=(await cookies()).get(sessionCookie)?.value;
   try{
     if(!config||!token) throw new Error();
     const response=await fetch(config.url+"/rest/v1/application_drafts?select=full_name,telephone,qualification,experience,updated_at&user_id=eq."+encodeURIComponent(account.id),{headers:{apikey:config.key,Authorization:"Bearer "+token},cache:"no-store",signal:AbortSignal.timeout(8000)});
     if(!response.ok) throw new Error();
     const rows=await response.json();
     if(!Array.isArray(rows)) throw new Error();
     if(rows.length){draft=rows[0];exists=true;}
   }catch{unavailable=true;}
 }
 const sections=[{id:"personal",label:"Personal details",done:!!(draft.full_name&&draft.telephone)},{id:"qualifications",label:"Academic qualifications",done:!!draft.qualification},{id:"experience",label:"Professional experience",done:!!draft.experience}];
 const completed=sections.filter(s=>s.done).length;
 return <main className="nw">
   <header className="nw-header"><Brand/><form action={signOut}><button className="nw-secondary">Sign out</button></form></header>
   <div className="nw-layout">
   <aside className="nw-nav"><div className="nw-nav-label">Member services</div><a href="#overview" className="nw-active">Overview</a>{applicant&&<><a href="#personal">Personal details</a><a href="#qualifications">Qualifications</a><a href="#experience">Experience</a><a href="#documents">Documents</a><a href="#review">Review and submission</a></>}<div className="nw-account">{account.email}</div></aside>
   <div className="nw-main" id="overview">
   <div className="nw-title"><div><h1>{heading}</h1><p>{applicant?"Prepare and manage your membership application.":"Your account access is confirmed."}</p></div><span className="nw-badge">Controlled testing</span></div>
   {staff&&<p className="nw-notice">Administrative services remain unavailable until MFA and permission checks are complete.</p>}
   {applicant?<><div className="nw-summary"><section className="nw-card"><span className="nw-kicker">Application status</span><h2>{exists?"Draft in progress":"Not started"}</h2><p>Save your details and return at any time.</p><a href="#personal" className="nw-primary">{exists?"Continue application":"Start application"}</a></section><section className="nw-card"><span className="nw-kicker">Draft preparation</span><h2>{completed} of 3 sections</h2><progress max={3} value={completed}/><p>{exists&&draft.updated_at?"Last saved: "+new Date(draft.updated_at).toLocaleDateString("en-GB",{timeZone:"Africa/Lagos"}):"No draft saved yet"}</p></section></div>
   <section className="nw-card nw-check"><h2>Application checklist</h2>{sections.map(s=><a key={s.id} href={"#"+s.id}><span>{s.done?"✓":"○"}</span>{s.label}<small>{s.done?"Saved":"Incomplete"}</small></a>)}<a href="#documents"><span>○</span>Supporting documents<small>Not enabled</small></a><a href="#review"><span>○</span>Review and submission<small>Not enabled</small></a></section>
   {notice&&<p role="status" className="nw-notice">{notice==="saved"?"Your draft has been saved.":notice==="invalid"?"Check the length of your entries.":"Your draft could not be saved. Please retry."}</p>}
   {unavailable?<p role="alert" className="nw-notice">Draft storage is temporarily unavailable. Refresh before editing.</p>:<form action={saveDraft} className="nw-form">
   <section id="personal" className="nw-card"><h2>Personal details</h2><p>Use fictional information during testing.</p><div className="nw-fields"><label>Full name<input name="full_name" maxLength={150} defaultValue={draft.full_name}/></label><label>Telephone<input name="telephone" type="tel" maxLength={40} defaultValue={draft.telephone}/></label><label>Email address<input value={account.email} readOnly/></label></div></section>
   <section id="qualifications" className="nw-card"><h2>Academic qualifications</h2><p>Enter institutions, qualifications and award years.</p><label>Qualifications<textarea name="qualification" rows={4} maxLength={2000} defaultValue={draft.qualification}/></label></section>
   <section id="experience" className="nw-card"><h2>Professional experience</h2><p>Include relevant employers, positions and projects.</p><label>Experience<textarea name="experience" rows={5} maxLength={4000} defaultValue={draft.experience}/></label></section>
   <div className="nw-save"><span>Drafts are private to your account.</span><button className="nw-primary" type="submit">Save draft</button></div></form>}
   <section id="documents" className="nw-card"><h2>Supporting documents</h2><p>Uploads are not yet enabled. Do not upload or send personal documents during testing.</p></section>
   <section id="review" className="nw-card"><h2>Review and submission</h2><p>Formal submission will open after membership requirements and approval rules are confirmed.</p></section></>:<section className="nw-card"><h2>Account access confirmed</h2><p>Membership services are being prepared.</p></section>}
   </div></div>
 </main>;
}
