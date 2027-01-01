// Short human-facing aliases only. Full immutable references remain canonical.
export function displayReference(value:string|null|undefined):string{
 const raw=value||"";
 const match=raw.match(/^(NIM-V2|NIM-FEE-TEST-RCT|NIM-SUB-TEST-RCT|NIMFEETEST|NIMSUBTEST|TEST-V2|TEST-LIST)-([0-9a-f]{32})$/i);
 if(!match)return raw;
 const prefixes:Record<string,string>={"NIM-V2":"APP","NIM-FEE-TEST-RCT":"RCT","NIM-SUB-TEST-RCT":"SUB-RCT","NIMFEETEST":"PAY","NIMSUBTEST":"SUB-PAY","TEST-V2":"TEST-MEM","TEST-LIST":"TEST-LIST"};
 const code=match[2].slice(0,12).toUpperCase().match(/.{4}/g)!.join("-");
 return "NIM-"+prefixes[match[1].toUpperCase()]+"-"+code;
}
export function lagosPaymentDate(value:string|null|undefined):string{
 if(!value)return "Not recorded";
 const date=new Date(value);
 if(Number.isNaN(date.valueOf()))return "Not recorded";
 return new Intl.DateTimeFormat("en-GB",{timeZone:"Africa/Lagos",day:"2-digit",month:"short",year:"numeric",hour:"2-digit",minute:"2-digit",second:"2-digit",hourCycle:"h23"}).format(date)+" WAT";
}
