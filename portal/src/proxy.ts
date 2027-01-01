import { NextRequest, NextResponse } from "next/server";

// Until real membership workflows are ready, legacy sample routes are not public.
export function proxy(request: NextRequest) {
  const path = request.nextUrl.pathname;
  if (/^\/t\/[A-Za-z0-9_-]{16}$/.test(path) || path === "/api/internal/v3-renewal-mail" || path === "/api/v3/renewal-test" || path === "/v3-renewal-return" || path === "/" || path === "/api/v3/renewal-receipt" || path === "/account" || path === "/account/" ||
      path === "/membership" || path === "/membership/" || path === "/privacy" || path === "/privacy/" || path === "/auth/access" || path === "/auth/invite" || path === "/auth/callback" || path === "/api/certificates/specimen" || path === "/api/receipts" || path === "/api/paystack/callback" || path === "/api/paystack/webhook" || path === "/api/internal/v2-evidence" || path === "/api/internal/v2-mail" || path === "/api/v3/evidence" || path === "/api/v3/certificate-specimen" || path === "/api/v3/certificate-design" || path === "/api/v3/certificate-artifact" || path === "/api/v3/certificate-test-service" || path === "/api/v3/admin-export" || path === "/api/v3/receipt" || path === "/api/v3/benefactor-mail" || path === "/api/v3/account-invite-mail" || path === "/api/v3/paystack-test" || path === "/api/v3/guest-payment" || path === "/benefactor" || path === "/benefactor/" || path === "/benefactor-payment" || path === "/benefactor-payment/" || path === "/v3-payment-return" || path === "/favicon.ico" || path.startsWith("/_next/") ||
      path.startsWith("/brand/") || path.startsWith("/media/")) {
    return NextResponse.next();
  }
  return NextResponse.redirect(new URL("/", request.url));
}
export const config = { matcher: ["/((?!_next/static|_next/image).*)"] };
