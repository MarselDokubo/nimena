import {receiptLogoJPEG} from "./v2-receipt-logo";
import {displayReference,lagosPaymentDate} from "./v2-display-reference";
type Receipt={reference:string;receipt:string;amount_kobo:number;currency:string;grade:string;description:string;case_reference?:string;membership_number?:string;period_start?:string;period_end?:string;paid_at:string;applicant_name?:string|null;payer_email?:string|null};
// Fixed coordinates, standard PDF fonts and ASCII-safe PDF literal escaping.
export function receiptPDF(r:Receipt):Uint8Array{
 const clean=(v:unknown)=>String(v??"").normalize("NFC").replace(/[\x00-\x1f\x7f]/g," ").replace(/[^\x20-\x7e\xa0-\xff]/g,c=>c.normalize("NFKD").replace(/[\u0300-\u036f]/g,"").replace(/[^\x20-\x7e]/g,"?"));
 // Escape original backslashes separately, before octal encoding.
 const safe=(v:unknown)=>clean(v).replace(/[\\()\x80-\xff]/g,c=>c.charCodeAt(0)>127?"\\"+c.charCodeAt(0).toString(8).padStart(3,"0"):"\\"+c);
 const navy="0.063 0.18 0.31",gray="0.34 0.42 0.50",green="0.10 0.38 0.27",gold="0.72 0.57 0.30";
 let stream="";
 const rect=(x:number,y:number,w:number,h:number,color:string)=>{stream+=color+" rg "+x+" "+y+" "+w+" "+h+" re f\n";};
 const line=(x:number,y:number,w:number)=>{stream+="0.87 0.90 0.93 RG .7 w "+x+" "+y+" m "+(x+w)+" "+y+" l S\n";};
 const text=(x:number,y:number,size:number,value:unknown,bold=false,color=navy)=>{stream+=color+" rg BT /"+(bold?"F2":"F1")+" "+size+" Tf 1 0 0 1 "+x+" "+y+" Tm ("+safe(value)+") Tj ET\n";};
 const wrap=(v:unknown,n:number)=>{const lines:string[]=[];let rest=clean(v).trim();while(rest.length>n){let i=rest.lastIndexOf(" ",n);if(i<1)i=n;lines.push(rest.slice(0,i));rest=rest.slice(i).trim();}if(rest)lines.push(rest);return lines;};
 const field=(x:number,y:number,label:string,value:unknown,width=48)=>{text(x,y,8.5,label.toUpperCase(),true,gray);const lines=wrap(value,width);lines.slice(0,3).forEach((s,i)=>text(x,y-17-i*13,10.5,s+(i===2&&lines.length>3?"...":"")));};
 const amount=(r.currency==="USD"?"USD":"NGN")+" "+(r.amount_kobo/100).toLocaleString("en-NG",{minimumFractionDigits:2,maximumFractionDigits:2});
 const grade=r.grade==="honorary"?"Honorary Fellow":r.grade.charAt(0).toUpperCase()+r.grade.slice(1);
 rect(0,833,595,9,navy);rect(0,830,595,3,gold);
 stream+="q 58 0 0 60.19 42 747 cm /Logo Do Q\n";
 text(116,789,23,"NIMENA",true);text(116,773,9.5,"Nigerian Institution of Marine Engineers and Naval Architects");text(116,759,9,"Membership Secretariat  |  8 Liverpool Road, Apapa, Lagos",false,gray);
 line(42,737,511);
 text(42,702,27,"Payment receipt",true);text(42,684,10,"SANDBOX TRANSACTION  /  "+displayReference(r.receipt),false,gray);
 rect(42,582,511,83,navy);text(58,640,9,"AMOUNT PAID",true,"0.82 0.88 0.94");text(58,603,30,amount,true,"1 1 1");
 rect(423,616,113,27,"0.90 0.96 0.92");text(434,626,9,"VERIFIED PAYMENT",true,green);
 text(42,555,12,"Payment details",true);line(42,545,511);
 field(42,525,"Applicant / member",r.applicant_name||"Name not recorded",78);
 field(42,460,"Membership grade",grade,32);field(302,460,"Payment purpose",r.description,33);
 field(42,410,"Payment date (Nigeria)",lagosPaymentDate(r.paid_at),37);field(302,410,"Payment channel","Paystack sandbox",33);
 field(42,360,r.case_reference?"Application reference":"Membership number",r.case_reference?displayReference(r.case_reference):r.membership_number||"Not recorded",40);
 field(302,360,"Receipt number",displayReference(r.receipt),35);
 if(r.period_start)field(42,310,"Subscription period",r.period_start+" to "+r.period_end,76);
 line(42,260,511);
 text(42,240,11,"Reconciliation details",true);
 field(42,219,"Full Paystack transaction reference",r.reference,84);
 field(42,177,"Full receipt reference",r.receipt,84);
 if(r.case_reference)field(42,135,"Full application reference",r.case_reference,84);
 rect(42,67,511,35,"0.98 0.95 0.90");text(54,86,9,"SANDBOX ONLY - NOT AN OFFICIAL FINANCIAL RECEIPT",true,"0.45 0.30 0.12");text(54,74,8,"No real money collected. This is not proof of membership or financial standing.",false,"0.45 0.30 0.12");
 line(42,51,511);text(42,35,8.5,"membership@nimena.org.ng  |  www.nimena.org.ng",false,gray);text(480,35,8.5,"PAGE 1 OF 1",false,gray);
 const jpg=Buffer.from(receiptLogoJPEG,"base64").toString("hex")+">";
 const objects=["<< /Type /Catalog /Pages 2 0 R >>","<< /Type /Pages /Kids [3 0 R] /Count 1 >>","<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R /F2 5 0 R >> /XObject << /Logo 7 0 R >> >> /Contents 6 0 R >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>","<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>","<< /Length "+Buffer.byteLength(stream,"ascii")+" >>\nstream\n"+stream+"endstream","<< /Type /XObject /Subtype /Image /Width 106 /Height 110 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter [/ASCIIHexDecode /DCTDecode] /Length "+jpg.length+" >>\nstream\n"+jpg+"\nendstream"];
 let pdf="%PDF-1.4\n";const offsets=[0];objects.forEach((obj,i)=>{offsets.push(Buffer.byteLength(pdf,"ascii"));pdf+=(i+1)+" 0 obj\n"+obj+"\nendobj\n";});const start=Buffer.byteLength(pdf,"ascii");pdf+="xref\n0 "+offsets.length+"\n0000000000 65535 f \n"+offsets.slice(1).map(n=>String(n).padStart(10,"0")+" 00000 n \n").join("")+"trailer\n<< /Size "+offsets.length+" /Root 1 0 R >>\nstartxref\n"+start+"\n%%EOF\n";return Uint8Array.from(Buffer.from(pdf,"ascii"));
}
