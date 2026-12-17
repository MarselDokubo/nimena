import type {Metadata} from "next";
import {GuestBenefactor} from "./guest-benefactor";
export const metadata:Metadata={title:"Financial support confirmation",robots:{index:false,follow:false},referrer:"no-referrer"};
export default function BenefactorPage(){return <GuestBenefactor/>;}
