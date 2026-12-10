import {PendingButton} from "@/components/pending-button";
import {workflowRequest} from "@/lib/application-workflow";
import {MFAPanel} from "./mfa-panel";
import {recognitionAction} from "./v2-recognition-actions";
type Invitation={case_id:string;version:number;reference:string;name:string};
export async function V2Nominee({account}:{account:{aal:string;factors:{id:string}[]}}){
 if(account.aal!=="aal2")return <section className="nw-card"><h2>Nominee account consent</h2><p>Complete MFA to view invitations addressed to your verified account.</p><MFAPanel factors={account.factors}/></section>;
 const r=await workflowRequest("rpc/v2_honorary_account_invitations",{});
 if(!r?.ok)return <section className="nw-card"><h2>Nominee invitations</h2><p>Invitation service unavailable.</p></section>;
 const items:Invitation[]=await r.json();
 return <section className="nw-card"><h2>Honorary Fellowship account invitations</h2><p>Accept only if you are authorized to represent the fictional nominee in this preview. Account consent does not grant a membership award or confirm investiture.</p>{items.length===0&&<p>No outstanding invitations.</p>}{items.map(i=><article className="nw-qualification" key={i.case_id}><h3>{i.name}</h3><p>{i.reference} · Version {i.version}</p><form action={recognitionAction}><input type="hidden" name="operation" value="accept"/><input type="hidden" name="case_id" value={i.case_id}/><input type="hidden" name="version" value={i.version}/><label style={{display:"flex",alignItems:"center",gap:10,margin:"16px 0"}}><input type="checkbox" name="consent" required style={{width:18,height:18,margin:0}}/>I consent to linking this verified account to this exact fictional nomination.</label><PendingButton pendingLabel="Accepting invitation…" className="nw-primary">Accept account invitation</PendingButton></form></article>)}</section>;
}
