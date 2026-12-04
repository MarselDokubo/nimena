
export async function sendSubmissionEmail(email:string,reference:string,submittedAt:string){
 const key=process.env.RESEND_API_KEY,from=process.env.NIMENA_EMAIL_FROM;
 if(!key||!from)return false;
 if(!/^NIM-T-[A-F0-9]{32}$/.test(reference)||!email)return false;
 const date=new Intl.DateTimeFormat("en-GB",{dateStyle:"long",timeZone:"Africa/Lagos"}).format(new Date(submittedAt));
 const text="Dear Applicant,\n\nYour controlled-test membership application has been received by the Nigerian Institution of Marine Engineers and Naval Architects (NIMENA).\n\nApplication reference: "+reference+"\nDate submitted: "+date+"\nStatus: Submitted\n\nThis is a test acknowledgement, not an admission decision. Track your application at https://nimena-membership-portal.vercel.app/account?workspace=applicant&section=review\n\nMembership Secretariat\nNIMENA — A Division of the Nigerian Society of Engineers";
 try{
 const r=await fetch("https://api.resend.com/emails",{method:"POST",headers:{Authorization:"Bearer "+key,"Content-Type":"application/json","Idempotency-Key":"nimena-submission/"+reference},body:JSON.stringify({from,to:[email],subject:"NIMENA – Test Membership Application Acknowledgement",text,reply_to:"membership@nimena.org.ng"}),signal:AbortSignal.timeout(8000)});
 if(!r.ok)console.error("Submission email provider rejected request",r.status);
 return r.ok;
 }catch{console.error("Submission email request failed");return false;}
}
