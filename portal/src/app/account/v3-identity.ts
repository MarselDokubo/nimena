export const identityFields=[
 {field_key:"title",label:"Title",required:false},
 {field_key:"surname",label:"Surname / Last name",required:true},
 {field_key:"first_name",label:"First name",required:true},
 {field_key:"other_names",label:"Other names",required:false},
 {field_key:"birth_date",label:"Date of birth",required:false},
 {field_key:"sex",label:"Sex",required:false},
 {field_key:"country_origin",label:"Country of origin",required:false},
 {field_key:"country_residence",label:"Country of residence",required:false},
 {field_key:"phone",label:"Mobile phone number",required:true},
 {field_key:"address",label:"Permanent / correspondence address",required:false},
 {field_key:"city",label:"City / Town",required:false},
 {field_key:"state_province",label:"State / Province",required:false},
];
export const fundingLabels:Record<string,string>={self:"I will pay my own fees",individual:"An individual will support me",organisation:"An employer or organisation will support me"};
export function certificateName(v:Record<string,string>){
 return (v.name_order==="surname"?[v.surname,v.first_name,v.other_names]:[v.first_name,v.other_names,v.surname]).map(x=>(x||"").trim()).filter(Boolean).join(" ");
}
export function identityLabel(k:string){return identityFields.find(f=>f.field_key===k)?.label||({name:"Full name / certificate name",contact:"Contact reference (legacy)",email:"Registered account email",name_order:"Certificate name arrangement",name_confirmed:"Name confirmed",funding_preference:"Funding preference",declaration:"Declaration"} as Record<string,string>)[k]||k.replaceAll("_"," ");}
