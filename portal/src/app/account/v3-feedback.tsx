import {portalMessage} from "@/lib/v3-messages";
export function Feedback({code}:{code:string}){const m=portalMessage(code);return <div className={"nw-feedback nw-feedback-"+m.tone} role={m.tone==="error"?"alert":"status"}><strong>{m.title}</strong><p>{m.detail}</p></div>;}
