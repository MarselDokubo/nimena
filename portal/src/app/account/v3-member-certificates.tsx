import {revisedRequest} from "@/lib/v3-isolated";
export async function V3MemberCertificates({caseId}:{caseId:string}){
 const rows=await revisedRequest("certificate_member_list",{case_id:caseId});
 if(!Array.isArray(rows)||!rows.length)return null;
 return <section className="nw-card"><h2>Endorsed test certificate specimens</h2><p>For controlled testing only. Not an official certificate or proof of membership.</p>{rows.map(r=><article className="nw-qualification" key={r.id}><p>Version {r.version} · {r.endorsed_at}</p><p style={{overflowWrap:"anywhere"}}>SHA-256: {r.sha256}</p><a className="nw-secondary" href={"/api/v3/certificate-artifact?draft_id="+r.id}>Download test specimen</a><a className="nw-secondary" href={"/api/v3/certificate-artifact?draft_id="+r.id+"&format=proof"}>Download cryptographic endorsement proof</a></article>)}</section>;
}
