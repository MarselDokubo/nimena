import type {Metadata} from "next";
import {GuestPayment} from "./guest-payment";
export const metadata:Metadata={title:"Financial support payment",robots:{index:false,follow:false},referrer:"no-referrer"};
export default function Page(){return <GuestPayment/>;}
