"use server";

import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { authConfig, currentAccount, sessionCookie } from "@/lib/account-session";

export async function signIn(form: FormData) {
  const config = authConfig();
  const email = form.get("email");
  const password = form.get("password");
  if (!config) redirect("/?error=unavailable");
  if (typeof email !== "string" || typeof password !== "string" || !email.trim() || email.length > 254 || !password || password.length > 1024) redirect("/?error=credentials");
  let token = "";
  let lifetime = 0;
  try {
    const response = await fetch(config.url + "/auth/v1/token?grant_type=password", {
      method: "POST",
      headers: { apikey: config.key, "Content-Type": "application/json" },
      body: JSON.stringify({ email: email.trim(), password }),
      cache: "no-store",
      signal: AbortSignal.timeout(10000),
    });
    if (response.ok) {
      const data = await response.json();
      if (typeof data.access_token === "string" && data.user?.email_confirmed_at && !data.user?.is_anonymous) {
        token = data.access_token;
        lifetime = Math.min(3600, Number(data.expires_in) || 0);
      }
    }
  } catch {
    // Do not expose upstream errors or credentials to the browser.
  }
  if (!token || lifetime <= 0) redirect("/?error=credentials");
  const jar = await cookies();
  jar.set(sessionCookie, token, { httpOnly: true, secure: true, sameSite: "lax", path: "/", maxAge: lifetime });
  if (!(await currentAccount())) {
    jar.delete(sessionCookie);
    redirect("/?error=credentials");
  }
  redirect("/account");
}

export async function signOut() {
  const jar = await cookies();
  const token = jar.get(sessionCookie)?.value;
  const config = authConfig();
  if (token && config) {
    try {
      await fetch(config.url + "/auth/v1/logout?scope=local", {
        method: "POST",
        headers: { apikey: config.key, Authorization: "Bearer " + token },
        cache: "no-store",
        signal: AbortSignal.timeout(5000),
      });
    } catch { /* Always clear the local session. */ }
  }
  jar.delete(sessionCookie);
  redirect("/");
}
