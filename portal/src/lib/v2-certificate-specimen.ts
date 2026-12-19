import {receiptLogoJPEG} from "./v2-receipt-logo";
import {displayReference} from "./v2-display-reference";
// Preview only. Never call this renderer an issued credential or an endorsement.
export function certificateSpecimenPDF(data:{name:string;grade:string;reference:string;evaluationEndorsement?:boolean}):Uint8Array{
 const safe=(v:string)=>v.replace(/[^\x20-\x7e]/g,"?").replace(/([\\()])/g,"\\$1");
 const center=(y:number,size:number,v:string,font="F1")=>{
  const raw=v.replace(/[^\x20-\x7e]/g,"?").slice(0,110),width=raw.length*size*0.48;
  return "BT /"+font+" "+size+" Tf 1 0 0 1 "+Math.max(64,421-width/2)+" "+y+" Tm ("+safe(raw)+") Tj ET\n";
 };
 const grade=data.grade==="honorary"?"Honorary Fellow":data.grade==="fellow"?"Fellow":data.grade.charAt(0).toUpperCase()+data.grade.slice(1);
 let s="1 1 1 rg 0 0 842 595 re f\n0.08 0.20 0.34 RG 3 w 25 25 792 545 re S\n0.67 0.53 0.27 RG 1 w 34 34 774 527 re S\n0.08 0.20 0.34 rg\n";
 s+="q 58 0 0 60.19 55 485 cm /Logo Do Q\n0.67 0.53 0.27 RG .7 w 43 43 756 509 re S\n";
 s+=center(520,23,"The Nigerian Institution of Marine","F2")+center(491,23,"Engineers and Naval Architects","F2");
 s+="0.67 0.53 0.27 RG 1 w 221 468 m 621 468 l S\n0.08 0.20 0.34 rg\n"+center(423,30,"CERTIFICATE OF MEMBERSHIP","F1")+center(391,12,data.evaluationEndorsement?"EVALUATION SPECIMEN - VERIFY DETACHED PROOF":"UNSIGNED DESIGN SPECIMEN - PREVIEW ONLY","F3");
 s+=center(342,13,"This specimen illustrates the proposed certificate layout for")+center(300,data.name.length>55?16:24,data.name,"F2")+center(258,14,"Membership grade: "+grade,"F1")+center(229,12,"Controlled testing only - no membership is conferred");
 s+="0.67 0.53 0.27 RG 1 w 221 204 m 621 204 l S\n0.08 0.20 0.34 rg\n"+center(168,11,"Test reference: "+displayReference(data.reference))+center(126,12,data.evaluationEndorsement?"Specimen endorsement: see detached verification proof":"National Chairman endorsement: NOT ENDORSED","F3");
 s+="0.55 0.13 0.13 rg\n"+center(81,14,"SPECIMEN - NOT VALID AS A CREDENTIAL","F1")+center(60,10,"Official wording, logo, fonts, colours and secure signature require approval.");
 const jpg=Buffer.from(receiptLogoJPEG,"base64").toString("hex")+">";
 const objects=["<< /Type /Catalog /Pages 2 0 R >>","<< /Type /Pages /Kids [3 0 R] /Count 1 >>","<< /Type /Page /Parent 2 0 R /MediaBox [0 0 842 595] /Resources << /Font << /F1 4 0 R /F2 5 0 R /F3 6 0 R >> /XObject << /Logo 8 0 R >> >> /Contents 7 0 R >>","<< /Type /Font /Subtype /Type1 /BaseFont /Times-Roman >>","<< /Type /Font /Subtype /Type1 /BaseFont /Times-Italic >>","<< /Type /Font /Subtype /Type1 /BaseFont /Times-Bold >>","<< /Length "+Buffer.byteLength(s,"ascii")+" >>\nstream\n"+s+"endstream","<< /Type /XObject /Subtype /Image /Width 106 /Height 110 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter [/ASCIIHexDecode /DCTDecode] /Length "+jpg.length+" >>\nstream\n"+jpg+"\nendstream"];
 let pdf="%PDF-1.4\n";const offsets=[0];for(let i=0;i<objects.length;i++){offsets.push(Buffer.byteLength(pdf,"ascii"));pdf+=(i+1)+" 0 obj\n"+objects[i]+"\nendobj\n";}
 const start=Buffer.byteLength(pdf,"ascii");pdf+="xref\n0 "+offsets.length+"\n0000000000 65535 f \n"+offsets.slice(1).map(n=>String(n).padStart(10,"0")+" 00000 n \n").join("")+"trailer\n<< /Size "+offsets.length+" /Root 1 0 R >>\nstartxref\n"+start+"\n%%EOF\n";return Uint8Array.from(Buffer.from(pdf,"ascii"));
}
