import { redirect } from "next/navigation";
import { currentAccount } from "@/lib/account-session";
import { signOut } from "@/app/auth-actions";
import { Brand } from "@/components/brand";

export const dynamic = "force-dynamic";

export default async function AccountPage() {
  const account = await currentAccount();
  if (!account) redirect("/");
  const staff = account.roles.some(role => ["membership_officer","committee_reviewer","council_approver","finance_officer","system_admin"].includes(role));
  const heading = staff ? "Staff account" : account.roles.includes("member") ? "Member account" : "Applicant account";
  return (
    <main style={{ minHeight: "100vh", background: "#f4f7f9", color: "#153650" }}>
      <header style={{ background: "#102e50", padding: "20px clamp(20px,5vw,70px)", display: "flex", alignItems: "center", justifyContent: "space-between", gap: 16, flexWrap: "wrap" }}>
        <Brand />
        <form action={signOut}><button className="button button--outline">Sign out</button></form>
      </header>
      <section style={{ maxWidth: 760, margin: "60px auto", padding: "0 24px" }}>
        <h1 style={{ fontWeight: 600, fontSize: "2rem" }}>{heading}</h1>
        <p>Signed in as {account.email}.</p>
        <div style={{ background: "white", border: "1px solid #dbe4eb", padding: 24, marginTop: 24 }}>
          <h2 style={{ fontSize: "1.2rem", fontWeight: 600 }}>Account access confirmed</h2>
          <p>Your workspace is being prepared. Membership records and administrative services are not yet available.</p>
          {staff && <p>Administrative services will remain unavailable until multi-factor authentication and permission checks are complete.</p>}
        </div>
      </section>
    </main>
  );
}
