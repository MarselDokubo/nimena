export type V3File={criterion:string;name:string;size:number};
export type V3Photo={name:string;src:string};
export type V3EvidenceRecord={id:string;criterion:string;case_revision:number;metadata:Record<string,unknown>;findings?:{status:string}[]};
export type V3SupportRecord={id:string;purpose:string;limit_kobo:number;state:string;case_revision?:number;accepted_kobo?:number|null};
