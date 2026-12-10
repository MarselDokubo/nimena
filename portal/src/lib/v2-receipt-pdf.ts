// Small dependency-free PDF renderer for controlled receipts (ASCII, standard PDF fonts).
// All data is escaped as PDF literal strings; coordinates and document structure are fixed.
type Receipt={reference:string;receipt:string;amount_kobo:number;currency:string;grade:string;description:string;case_reference?:string;membership_number?:string;period_start?:string;period_end?:string;paid_at:string};
export function receiptPDF(r:Receipt):Uint8Array{
 const literal=(v:unknown)=>String(v??"").replace(/[^\x20-\x7e]/g,"?").replace(/([\\()])/g,"\\$1");
 const text=(x:number,y:number,s:number,v:unknown,bold=false)=>"BT /"+(bold?"F2":"F1")+" "+s+" Tf 1 0 0 1 "+x+" "+y+" Tm ("+literal(v)+") Tj ET\n";
 let stream="0.06 0.18 0.31 rg 0 712 595 130 re f\n1 1 1 rg\n";
 stream+=text(48,795,22,"NIMENA",true)+text(48,773,10,"Nigerian Institution of Marine Engineers and Naval Architects")+text(48,740,15,"SANDBOX PAYMENT RECEIPT",true);
 stream+="0.08 0.16 0.24 rg\n"+text(48,676,11,"Verified test transaction",true)+text(48,636,28,"NGN "+(r.amount_kobo/100).toLocaleString("en-NG",{minimumFractionDigits:2,maximumFractionDigits:2}),true);
 const fields=[["Receipt reference",r.receipt],["Paystack reference",r.reference],["Description",r.description],["Membership grade",r.grade],["Record",r.case_reference||r.membership_number||"-"],...(r.period_start?[["Subscription period",r.period_start+" to "+r.period_end]]:[]),["Paid (UTC)",new Date(r.paid_at).toISOString().replace("T"," ").slice(0,19)]];
 let y=586;for(const [label,value] of fields){stream+="0.37 0.45 0.52 rg\n"+text(48,y,10,label)+"0.08 0.16 0.24 rg\n"+text(48,y-17,11,value);y-=50;}
 stream+="0.82 0.86 0.89 RG 48 142 m 547 142 l S\n0.55 0.13 0.13 rg\n"+text(48,120,12,"TEST ONLY - NOT AN OFFICIAL RECEIPT",true)+text(48,103,10,"No real money collected. Not proof of membership or financial standing.")+text(48,87,10,"Status may change; verify the current record in the member portal.");
 const objects=["<< /Type /Catalog /Pages 2 0 R >>","<< /Type /Pages /Kids [3 0 R] /Count 1 >>","<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R /F2 5 0 R >> >> /Contents 6 0 R >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>","<< /Length "+Buffer.byteLength(stream,"ascii")+" >>\nstream\n"+stream+"endstream"];
 let pdf="%PDF-1.4\n";const offsets=[0];objects.forEach((obj,i)=>{offsets.push(Buffer.byteLength(pdf,"ascii"));pdf+=(i+1)+" 0 obj\n"+obj+"\nendobj\n";});const start=Buffer.byteLength(pdf,"ascii");pdf+="xref\n0 "+offsets.length+"\n0000000000 65535 f \n"+offsets.slice(1).map(n=>String(n).padStart(10,"0")+" 00000 n \n").join("")+"trailer\n<< /Size "+offsets.length+" /Root 1 0 R >>\nstartxref\n"+start+"\n%%EOF\n";return Uint8Array.from(Buffer.from(pdf,"ascii"));
}
