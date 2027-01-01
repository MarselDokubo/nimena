export type NoticeTone="success"|"error"|"warning"|"info";
export function portalMessage(code:string):{tone:NoticeTone;title:string;detail:string}{
 const map:Record<string,{tone:NoticeTone;title:string;detail:string}>={
 admin_saved:{tone:"success",title:"Changes saved",detail:"Your administrative changes have been recorded."},
 certificate_saved:{tone:"success",title:"Certificate record updated",detail:"The certificate record has been saved. This does not issue an official credential."},
 institutional_saved:{tone:"success",title:"Action recorded",detail:"The application has been updated. Review its current status below."},
 sponsor_saved:{tone:"success",title:"Response saved",detail:"Your sponsorship response has been recorded."},
 sponsor_blocked:{tone:"error",title:"Sponsorship could not be updated",detail:"Check your eligibility and the current application version, or contact the Secretariat."},
 mail_sent:{tone:"success",title:"Invitation sent",detail:"You can follow its status in your financial support requests."},
 mail_not_queued:{tone:"info",title:"Invitation already processed",detail:"Check the invitation status before sending another request."},
 mail_failed:{tone:"warning",title:"Email could not be confirmed",detail:"Your request has been saved. Check its status before trying again."},
 saved:{tone:"success",title:"Changes saved",detail:"Your record has been updated."},
 incomplete:{tone:"error",title:"Application incomplete",detail:"Complete the required fields and attach the required supporting documents before submitting."},
 payment_verified:{tone:"success",title:"Sandbox payment verified",detail:"The transaction has been recorded. No actual funds were collected."},
 payment_ready:{tone:"info",title:"Checkout available",detail:"Open the payment section to continue."},
 payment_pending:{tone:"info",title:"Payment verification pending",detail:"Check the transaction again before starting a new payment."},
 payment_unavailable:{tone:"warning",title:"Payment service unavailable",detail:"No payment has been confirmed. Try again or contact Finance."},
 payment_reversed:{tone:"warning",title:"Payment reversed",detail:"The outstanding balance has been updated. Contact Finance if you need assistance."},
 payment_failed:{tone:"error",title:"Payment unsuccessful",detail:"Check the transaction status before trying again."},
 payment_abandoned:{tone:"warning",title:"Checkout not completed",detail:"Return to the payment section to continue."},
 payment_init_unknown:{tone:"warning",title:"Checkout status uncertain",detail:"Do not start another payment until this transaction is reconciled."}
 };
 return map[code]||{tone:"error",title:"Action could not be completed",detail:"Check your information, permissions and outstanding requirements. If the problem continues, contact the Secretariat."};
}
export function statusLabel(value:unknown){const s=String(value??"");const map:Record<string,string>={provider_accepted:"Email sent",delivery_unknown:"Delivery unconfirmed",not_sent:"Not sent",sending:"Sending",test_ready:"Submitted",active_test:"Active (evaluation)",verified_accepted:"Verified and accepted",init_unknown:"Verification required",partial_paid:"Partially paid",guest_pending:"Benefactor payment pending",not_started:"Not paid",awaiting_render:"Awaiting preparation",endorsed_test:"Endorsed specimen",P:"Pending",M:"Met",N:"Not met",NA:"Not applicable"};return map[s]||s.replaceAll("_"," ").replace(/^./,c=>c.toUpperCase());}
