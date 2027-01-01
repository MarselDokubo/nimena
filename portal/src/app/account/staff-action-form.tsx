"use client";
import {useActionState} from "react";
import {staffAction} from "./staff-actions";
export function StaffActionForm({id,operations}:{id:string;operations:{value:string;label:string}[]}){
 const [state,action,pending]=useActionState(staffAction,{message:""});
 return <form action={action} className="nw-card"><input type="hidden" name="id" value={id}/><div className="nw-fields"><label className="nw-outlined-field"><span className="nw-field-caption">Decision</span><select name="operation" required>{operations.map(o=><option key={o.value} value={o.value}>{o.label}</option>)}</select></label>{operations.some(o=>o.value==="invoice")&&<label className="nw-outlined-field"><span className="nw-field-caption">Test amount (NGN, invoice only)</span><input name="amount" type="number" min="0" step=".01"/></label>}<label className="nw-outlined-field"><span className="nw-field-caption">Decision note / test payment reference</span><textarea name="note" required minLength={3} maxLength={2000} rows={3}/></label></div><button className="nw-primary" disabled={pending}>{pending?"Recording…":"Record test decision"}</button>{state.message&&<p role="status">{state.message}</p>}</form>
}
