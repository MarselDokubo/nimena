// Workbook aggregation only; numeric months are entered by the reviewer, not inferred from dates.
export type ServiceMonths={kind:"Sea"|"Shore";eligible:string;senior:string};
export function calculateMonths(rows:ServiceMonths[]){
 let sea=0,responsible=0,shore=0,entered=0;const errors:string[]=[];
 const parse=(s:string)=>/^\d+(?:\.\d{1,6})?$/.test(s.trim())?Math.round(Number(s)*1e6):NaN;
 rows.forEach((r,i)=>{if(!r.eligible.trim()&&(!r.senior.trim()||Number(r.senior)===0))return;
 const e=parse(r.eligible),f=r.kind==="Shore"?0:parse(r.senior);entered++;
 if(!Number.isSafeInteger(e)||!Number.isSafeInteger(f)||e<0||f<0||e>1200e6||f>e||(r.kind==="Shore"&&Number(r.senior)!==0)){errors.push("Period "+(i+1)+": enter valid eligible months and a responsible sea subset no larger than eligible sea months.");return;}
 if(r.kind==="Sea"){sea+=e;responsible+=f;}else shore+=e;
 });
 const credit=Math.min(shore,12e6),total=sea+credit;
 return {sea:sea/1e6,responsible:responsible/1e6,shore:shore/1e6,credit:credit/1e6,excluded:(shore-credit)/1e6,total:total/1e6,errors,status:errors.length?"invalid":!entered?"pending":sea>=24e6&&responsible>=12e6&&responsible<=sea&&total>=36e6?"met":"not_met"};
}
