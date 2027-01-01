import {PendingButton} from "@/components/pending-button";
import { redirect } from "next/navigation";
import { cookies } from "next/headers";
import { currentAccount,authConfig,sessionCookie } from "@/lib/account-session";
import { signOut } from "@/app/auth-actions";
import { Icon } from "@/components/icon";
import type { IconName } from "@/components/icon";
import { Brand } from "@/components/brand";
import { DraftForm } from "./draft-form";
import { RoleWorkspace,workspaceFor } from "./role-workspace";
import { policyCatalog } from "@/lib/membership-policy";
import { GradeSelector } from "./grade-selector";
import { QualificationEditor } from "./qualification-editor";
import type { Qualification } from "./qualification-editor";
import { ExperienceEditor } from "./experience-editor";
import type { Experience } from "./experience-editor";
import { EvidencePanel } from "./evidence-panel";
import { categories,listEvidence,suggested } from "@/lib/draft-evidence";
import { removePassport } from "./evidence-actions";
import { PassportPanel,PrintApplication } from "./passport-panel";
import { passportPhoto } from "@/lib/draft-evidence";
import { PersonalProfile,BackgroundEditor } from "./background-editor";
import { backgroundSchemas,profileFields,maritimeRoute } from "@/lib/application-background";
import type { BackgroundKey,RecordFields } from "@/lib/application-background";
import { ownSubmission } from "@/lib/application-workflow";
import { AcknowledgementButton } from "./acknowledgement-button";
import { SubmissionPanel } from "./submission-panel";
import { MFAPanel } from "./mfa-panel";
import {V2Workspace} from "./v2-workspace";
import {V3Shell,V3Workspace} from "./v3-workspace";
import "./workspace.css";

export const dynamic = "force-dynamic";
type Draft = {personal_profile?:RecordFields;professional_memberships?:RecordFields[];engineering_registrations?:RecordFields[];maritime_credentials?:RecordFields[];sea_service_records?:RecordFields[];completed_background_sections?:string[];full_name:string;telephone:string;qualification:string;qualification_records?:Qualification[];experience:string;experience_records?:Experience[];updated_at?:string;created_at?:string;grade_code?:string|null;route_code?:string|null;policy_code?:string|null};
const empty:Draft={full_name:"",telephone:"",qualification:"",experience:""};

export default async function AccountPage({searchParams}:{searchParams:Promise<{draft?:string;section?:string;workspace?:string;document?:string;q?:string;status?:string;result?:string;case?:string;view?:string;office?:string;adminPage?:string}>}) {
 const account=await currentAccount();
 if(!account) redirect("/");
 const {draft:notice,section,workspace,document:documentNotice,q,status,result,case:caseId,view,office,adminPage}=await searchParams;
 if(process.env.VERCEL_ENV==="preview"&&process.env.NIMENA_V3_ISOLATED==="true"){
 if(account.aal!=="aal2"&&account.roles.some(r=>r==="v3_reviewer"||r==="v3_benefactor"||r==="v3_sponsor"||r==="v3_officer"||r==="v3_nominator"||r==="v3_admin"||r==="v3_auditor"))return <V3Shell email={account.email} heading="Secure your account"><MFAPanel factors={account.factors}/></V3Shell>;
 return <V3Workspace email={account.email} caseId={caseId} result={result} view={view} office={office} section={section} search={q} adminPage={adminPage}/>;
 }
 if(workspace==="revised"&&process.env.VERCEL_ENV!=="production")return <V3Workspace email={account.email} caseId={caseId} result={result} view={view} office={office} section={section} search={q} adminPage={adminPage}/>;
 if(process.env.NIMENA_V2_ENABLED==="true"&&workspace!=="legacy")return <V2Workspace account={account} result={result} caseId={caseId} section={section} view={view}/>;
 const roles=account.roles.filter(role=>role==="applicant"||workspaceFor(role));
 const selected=workspace&&roles.includes(workspace)?workspace:["system_admin","membership_officer","committee_reviewer","council_approver","finance_officer","member","applicant"].find(role=>roles.includes(role));
 if(!selected) redirect("/");
 const applicant=selected==="applicant";
 const staff=!applicant&&selected!=="member";
 const roleView=workspaceFor(selected);
 const heading=applicant?"Applicant workspace":roleView?.title||"Account";
 let active=["grade","personal","qualifications","experience","memberships","registrations","maritime","sea","documents","review"].includes(section||"")?section:"overview";
 const href=(id:string)=>"/account?workspace="+encodeURIComponent(selected)+"&section="+id;
 let draft=empty, exists=false, unavailable=false;
 if(applicant){
   const config=authConfig(), token=(await cookies()).get(sessionCookie)?.value;
   try{
     if(!config||!token) throw new Error();
     const response=await fetch(config.url+"/rest/v1/application_drafts?select=personal_profile,professional_memberships,engineering_registrations,maritime_credentials,sea_service_records,completed_background_sections,full_name,telephone,qualification,qualification_records,experience,experience_records,updated_at,created_at,grade_code,route_code,policy_code&user_id=eq."+encodeURIComponent(account.id),{headers:{apikey:config.key,Authorization:"Bearer "+token},cache:"no-store",signal:AbortSignal.timeout(8000)});
     if(!response.ok) throw new Error();
     const rows=await response.json();
     if(!Array.isArray(rows)) throw new Error();
     if(rows.length){draft=rows[0];exists=true;}
   }catch{unavailable=true;}
 }
 const submission=applicant?await ownSubmission(account.id):null;
 if(submission&&active!=="review")redirect(href("review"));
 const maritime=maritimeRoute(draft.route_code);
 if(!maritime&&(active==="maritime"||active==="sea"))active="registrations";
 const backgroundKeys:BackgroundKey[]=maritime?["memberships","registrations","maritime","sea"]:["memberships","registrations"];
 const profile=draft.personal_profile||{};
 const recordsFor=(key:BackgroundKey):RecordFields[]=>{const rows=draft[backgroundSchemas[key].column];return Array.isArray(rows)?rows.filter(r=>r&&typeof r==="object"&&Object.keys(backgroundSchemas[key].fields).every(f=>typeof r[f]==="string")):[];};
 const catalog=applicant?await policyCatalog():null;
 const chosenGrade=catalog?.grades.find(g=>g.code===draft.grade_code);
 const chosenRoute=catalog?.routes.find(r=>r.grade_code===draft.grade_code&&r.code===draft.route_code);
 const qualificationRecords=Array.isArray(draft.qualification_records)?draft.qualification_records.filter(q=>q&&typeof q.institution==="string"&&typeof q.qualification==="string"&&typeof q.discipline==="string"&&typeof q.award_year==="string"&&typeof q.status==="string"):[];
 const experienceRecords=Array.isArray(draft.experience_records)?draft.experience_records.filter(r=>r&&typeof r.current==="boolean"&&["employer","position","practice_type","start_date","end_date","responsibilities","projects"].every(k=>typeof r[k as keyof Experience]==="string")):[];
 const sections=[{id:"grade",label:"Membership grade and route",done:!!(chosenGrade&&chosenRoute&&draft.policy_code===catalog?.version.code)},{id:"personal",label:"Personal details",done:!!(draft.telephone&&Object.keys(profileFields).every(k=>profile[k]?.trim()))},{id:"qualifications",label:"Academic qualifications",done:qualificationRecords.some(q=>q.institution.trim()&&q.qualification.trim()&&q.discipline.trim()&&(q.status==="in_progress"||(q.status==="awarded"&&q.award_year)))},{id:"experience",label:"Professional experience",done:experienceRecords.some(r=>r.employer.trim()&&r.position.trim()&&r.start_date&&r.responsibilities.trim()&&(r.current||r.end_date))}];
 sections.push(...backgroundKeys.map(k=>({id:k,label:backgroundSchemas[k].title,done:!!draft.completed_background_sections?.includes(k)&&(!["maritime","sea"].includes(k)||recordsFor(k).length>0)})));
 const evidence=applicant&&exists&&!unavailable&&["documents","review","overview"].includes(active||"")?await listEvidence():null;
 const photo=applicant&&exists&&!unavailable&&["personal","review","overview"].includes(active||"")?await passportPhoto():null;
 if(active==="overview"&&photo===null)sections[1].done=false;
 const completed=sections.filter(s=>s.done).length;
 const total=sections.length+2;
 const nav: {id:string;label:string;icon:IconName}[]=[{id:"overview",label:"Overview",icon:"home"},{id:"grade",label:"Membership grade",icon:"card"},{id:"personal",label:"Personal details",icon:"users"},{id:"qualifications",label:"Qualifications",icon:"book"},{id:"experience",label:"Experience",icon:"chart"},...backgroundKeys.map(k=>({id:k,label:backgroundSchemas[k].title,icon:"file" as IconName})),{id:"documents",label:"Documents",icon:"file"},{id:"review",label:"Review and submission",icon:"check"}];
 const lastSaved=draft.updated_at?new Date(draft.updated_at).toLocaleString("en-GB",{timeZone:"Africa/Lagos",dateStyle:"medium",timeStyle:"short"}):"Not saved yet";
 return <main className="nw">
   <header className="nw-header"><Brand showNse={false}/><div className="nw-header-right"><div className="nw-avatar">{(draft.full_name||account.email).slice(0,1).toUpperCase()}</div><div className="nw-identity"><strong>{draft.full_name||account.email}</strong><small>{heading}</small></div><form action={signOut}><PendingButton pendingLabel="Signing out…" className="nw-secondary"><Icon name="logout"/> Sign out</PendingButton></form></div></header>
   <div className="nw-hero" role="img" aria-label="Ships moored at a maritime shipyard"/>
   <div className="nw-layout">
   <aside className="nw-nav"><div className="nw-nav-label">{heading}</div>{roles.length>1&&<div className="nw-role-switch">{roles.map(role=><a key={role} aria-current={role===selected?"page":undefined} href={"/account?workspace="+encodeURIComponent(role)}>{role==="applicant"?"Applicant":workspaceFor(role)?.title}</a>)}</div>}{(applicant?nav:[nav[0],...(roleView?.services||[]).map(s=>({id:s.id,label:s.title,icon:s.icon}))]).map(item=><a key={item.id} aria-current={applicant&&active===item.id?"page":undefined} href={applicant?href(item.id):"#"+item.id}><Icon name={item.icon}/>{item.label}</a>)}<div className="nw-account">{account.email}</div></aside>
   <div className="nw-main" id="overview">
   <div className="nw-title"><div><h1>{heading}</h1><p>{applicant?"Manage your membership application, track your progress and prepare your records for review.":"Your account access is confirmed."}</p></div><span className="nw-badge">Controlled testing</span></div>
   {staff&&account.aal!=="aal2"&&<MFAPanel factors={account.factors}/>}
   {applicant?<>{active==="overview"&&<><section className="nw-card nw-wide-progress"><div><h2>Application progress</h2><span>{completed} of {total} sections completed</span></div><div className="nw-progress"><progress max={total} value={completed} aria-label="Application progress"/><strong>{Math.round(completed/total*100)}%</strong></div></section>
   <div className="nw-overview-grid"><div className="nw-left-stack"><section className="nw-card nw-continue"><Icon name="file"/><div><span className="nw-kicker">Application status</span><h2>{unavailable?"Unavailable":exists?"In progress":"Not started"}</h2><p>{exists?"Your draft is saved. Complete the remaining sections to prepare for submission.":"Begin preparing your membership application."}</p><a href={href(sections.find(s=>!s.done)?.id||(evidence?.length?"review":"documents"))} className="nw-primary">{exists?"Continue application":"Start application"} <Icon name="arrow"/></a></div></section>
   <section className="nw-card nw-quick"><h2>Quick access</h2><div className="nw-shortcuts"><a href={href("personal")}><Icon name="users"/><span>Update your details</span><Icon name="chevron"/></a><a href={href("documents")}><Icon name="file"/><span>Supporting documents</span><Icon name="chevron"/></a><a href={href("review")}><Icon name="book"/><span>Review requirements</span><Icon name="chevron"/></a></div></section></div>
   <section className="nw-card nw-check"><h2>Application checklist</h2>{sections.map(s=><a key={s.id} href={href(s.id)}><span className={s.done?"nw-done":"nw-pending"}>{s.done?<Icon name="check"/>:null}</span><div><strong>{s.label}</strong></div><Icon name="chevron" className="nw-chevron"/></a>)}<a href={href("documents")}><span className="nw-pending"/><div><strong>Documents</strong><small>{evidence===null?"Not checked":evidence.length+" uploaded — not verified"}</small></div><Icon name="chevron" className="nw-chevron"/></a><a href={href("review")}><span className="nw-pending"/><div><strong>Review and submission</strong><small>Ready for review and test submission</small></div><Icon name="chevron" className="nw-chevron"/></a></section></div>
   <div className="nw-detail-grid"><section className="nw-card nw-detail"><h2>Application details</h2><dl><div><dt><Icon name="file"/> Application type</dt><dd>{chosenGrade?.name||"Not selected"}</dd></div><div><dt>Preferred route</dt><dd>{chosenRoute?.code||"Not selected"}</dd></div><div><dt><Icon name="calendar"/> Date started</dt><dd>{draft.created_at?new Date(draft.created_at).toLocaleDateString("en-GB",{timeZone:"Africa/Lagos",dateStyle:"medium"}):"Not started"}</dd></div><div><dt><Icon name="clock"/> Last updated</dt><dd>{lastSaved}</dd></div></dl></section><section className="nw-card nw-detail"><h2>Recent activity</h2>{exists?<dl><div><dt><Icon name="check"/> Draft saved</dt><dd>{lastSaved}</dd></div></dl>:<p>No saved activity yet.</p>}<p className="nw-activity-note">Use fictional information during controlled testing. Only fictional evidence may be uploaded. Formal submission is not yet available.</p></section></div>
   </>}
   {notice&&<p role="status" className="nw-notice">{notice==="saved"?"Previous section saved successfully.":notice==="invalid"?"Please check the required information and entry lengths.":"Your draft could not be saved. Please retry."}</p>}
   {active==="personal"&&photo&&<form id="remove-passport" action={removePassport}><input type="hidden" name="name" value={photo.name}/></form>}
   {unavailable?<p role="alert" className="nw-notice">Draft storage is temporarily unavailable. Refresh before editing.</p>:["grade","personal","qualifications","experience",...backgroundKeys].includes(active||"")&&<DraftForm key={active} section={active||"overview"}><input type="hidden" name="section" value={active}/>
   {active==="grade"&&<section className="nw-card"><h2>Membership grade and admission route</h2><p>Schedule 3 — draft policy guidance. Admission remains subject to verification and professional assessment.</p>{catalog?<GradeSelector grades={catalog.grades} routes={catalog.routes} rules={catalog.rules} initialGrade={draft.grade_code} initialRoute={draft.route_code}/>:<p role="alert">Policy guidance is unavailable. Please return later.</p>}</section>}
   {active==="personal"&&<section id="personal" className="nw-card"><h2>Personal details</h2><PassportPanel photo={photo} notice={documentNotice}/><PersonalProfile initial={profile} telephone={draft.telephone} email={account.email} legacy={draft.full_name}/></section>}
   {active==="qualifications"&&<section id="qualifications" className="nw-card"><h2>Academic qualifications</h2><QualificationEditor initial={qualificationRecords} legacy={draft.qualification}/></section>}
   {active==="experience"&&<section id="experience" className="nw-card"><h2>Professional experience</h2><ExperienceEditor initial={experienceRecords} legacy={draft.experience}/></section>}
   {backgroundKeys.includes(active as BackgroundKey)&&<section className="nw-card"><h2>{backgroundSchemas[active as BackgroundKey].title}{draft.grade_code==="student"&&["memberships","registrations"].includes(active||"")?" (optional)":""}</h2><BackgroundEditor section={active as BackgroundKey} initial={recordsFor(active as BackgroundKey)}/></section>}
   <div className="nw-save"><a href={href(({grade:"overview",personal:"grade",qualifications:"personal",experience:"qualifications",memberships:"experience",registrations:"memberships",maritime:"registrations",sea:"maritime"} as Record<string,string>)[active||""]||"overview")}>Back</a><PendingButton pendingLabel="Saving changes…" className="nw-primary" type="submit" disabled={active==="grade"&&!catalog}>Continue <Icon name="arrow"/></PendingButton></div></DraftForm>}
   {active==="documents"&&<section id="documents" className="nw-card"><h2>Supporting documents</h2>{chosenGrade&&chosenRoute?<EvidencePanel backHref={href(maritime?"sea":"registrations")} nextHref={href("review")} files={evidence} categories={categories} suggestions={suggested(draft.route_code)} notice={documentNotice}/>:<p>Save your membership grade and route before uploading evidence.</p>}</section>}
   {active==="review"&&<section id="review" className="nw-card"><div className="nw-print-controls"><h2>Review and submission</h2><p>Formal admission remains subject to institutional approval.</p>{!photo&&<p><a href={href("personal")}>Add your passport photograph</a> before completing your application.</p>}<PrintApplication/></div><article className="nw-application-sheet"><header className="nw-print-letterhead nw-original-letterhead"><div className="nw-letterhead-name">Nigerian Institution of Marine Engineers and Naval Architects</div><div className="nw-letterhead-division">A DIVISION OF</div><div className="nw-letterhead-nse">The Nigerian Society of Engineers</div><div className="nw-letterhead-center"><img src="/brand/nimena-logo.webp" alt="NIMENA"/><div>National Secretariat: 8 Liverpool Road, Apapa, Lagos.</div><div>Email: membership@nimena.org.ng</div><div>Tel: +234 708150 0161</div><h3>MEMBERSHIP APPLICATION FORM</h3><p>{submission?"Controlled test submission — "+submission.reference:"Draft — not submitted"}</p></div></header><div className="nw-print-personal"><div className="nw-application-photo-row">{photo?<img className="nw-passport" src={photo.src} alt="Applicant passport photograph"/>:<div className="nw-passport nw-photo-empty">Passport photograph</div>}</div><dl className="nw-review-summary"><dt>Membership grade</dt><dd>{chosenGrade?.name||"Not selected"}</dd><dt>Preferred route</dt><dd>{chosenRoute?.title||"Not selected"}</dd><dt>Policy version</dt><dd>{draft.policy_code||"Not selected"}</dd>{Object.entries(profileFields).map(([key,label])=><div className="nw-review-pair" key={key}><dt>{label}</dt><dd>{profile[key]||"Not entered"}</dd></div>)}<dt>Telephone</dt><dd>{draft.telephone||"Not entered"}</dd><dt>Email address</dt><dd>{account.email}</dd></dl></div><dl className="nw-review-summary nw-print-history"><dt>Academic qualifications</dt><dd>{qualificationRecords.length?<ul className="nw-qualification-summary">{qualificationRecords.map((q,i)=><li key={i}><strong>{q.qualification}</strong> — {q.discipline}<br/>{q.institution} · {q.status==="in_progress"?"In progress":q.award_year}</li>)}</ul>:draft.qualification?"Previously saved notes — convert to structured records in Qualifications.":"Not entered"}</dd><dt>Supporting documents</dt><dd>{evidence===null?"Unavailable":evidence.length?evidence.map(f=>categories[f.category]+": "+f.name.slice(37)).join("\n"):"No documents uploaded"}</dd><dt>Professional experience</dt><dd>{experienceRecords.length?<ul className="nw-qualification-summary">{experienceRecords.map((r,i)=><li key={i}><strong>{r.position}</strong> — {r.employer}<br/>{r.practice_type} · {r.start_date} to {r.current?"Present":r.end_date}<br/>{r.responsibilities}{r.projects&&<><br/>{r.projects}</>}</li>)}</ul>:draft.experience?"Previously saved notes — convert to structured records in Experience.":"Not entered"}</dd></dl>{backgroundKeys.map(k=><section key={k} className="nw-print-background"><h3>{backgroundSchemas[k].title}</h3>{recordsFor(k).length?<div className="nw-record-table"><table><thead><tr>{Object.values(backgroundSchemas[k].fields).map(label=><th key={label}>{label}</th>)}</tr></thead><tbody>{recordsFor(k).map((record,i)=><tr key={i}>{Object.keys(backgroundSchemas[k].fields).map(field=><td key={field}>{record[field]||"—"}</td>)}</tr>)}</tbody></table></div>:<p>{draft.completed_background_sections?.includes(k)?"None declared":"Not entered"}</p>}</section>)}<section className="nw-declaration"><h3>Applicant declaration</h3><p>I affirm that the information given in this application form are to the best of my knowledge complete and accurate.</p><div className="nw-signatures"><div>{submission?submission.signature_name:"Applicant signature"}</div><div>{submission?new Date(submission.submitted_at).toLocaleDateString("en-GB"):"Date"}</div></div></section><section className="nw-official"><h3>For official use only</h3><p>Reserved for authorised institutional officers. Not completed by the applicant.</p><div className="nw-signatures"><div>Date application received</div><div>Date application reviewed</div></div><div className="nw-official-recommendation">Recommendation</div><div className="nw-signatures"><div>Membership number</div><div>Date</div></div><div className="nw-signatures"><div>Chairman, Membership Committee — name/signature</div><div>Date</div></div><div className="nw-signatures"><div>National Chairman — name/signature</div><div>Date</div></div></section><p className="nw-document-revision">Digital draft · based on Form No. 1 Rev. 09 (April 2021) and Schedule 3</p></article>{submission?<section className="nw-card"><h2>Application tracking</h2><p>Reference: {submission.reference}</p><p>Status: {submission.status.replaceAll("_"," ")}</p><AcknowledgementButton/></section>:submission===null?<SubmissionPanel fullName={draft.full_name}/>:<p role="alert">Submission service unavailable.</p>}<div className="nw-print-controls"><a href={href("documents")}>Back</a></div></section>}</>:staff&&account.aal!=="aal2"?null:<RoleWorkspace role={selected} roles={roles} email={account.email} query={typeof q==="string"?q.slice(0,150):undefined} statusFilter={typeof status==="string"?status:undefined}/>}
   </div></div>
 </main>;
}
