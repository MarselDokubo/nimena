const label=(k:string)=>k.replaceAll("_"," ").replace(/^./,x=>x.toUpperCase());
function Rows({rows}:{rows:unknown}){return Array.isArray(rows)?rows.map((row,i)=><dl className="nw-review-summary" key={i}>{Object.entries(row||{}).filter(([,v])=>typeof v==="string"||typeof v==="number").map(([k,v])=><div className="nw-review-pair" key={k}><dt>{label(k)}</dt><dd style={{whiteSpace:"pre-wrap",overflowWrap:"anywhere"}}>{String(v)}</dd></div>)}</dl>):null;}
export function V2FellowshipSummary({records}:{records:unknown}){
 if(!records||typeof records!=="object"||Array.isArray(records))return <p>Fellowship checklist not entered.</p>;
 const f=records as Record<string,unknown>;
 return <><p>Declared standard-route information; pending institutional verification.</p><Rows rows={[Object.fromEntries(Object.entries(f).filter(([k])=>k!=="publications"&&k!=="agms"))]}/><h3>Publications</h3><Rows rows={f.publications}/><h3>AGM attendance</h3><Rows rows={f.agms}/></>;
}
