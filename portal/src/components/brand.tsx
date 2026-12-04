import Image from "next/image";
import Link from "next/link";

export function Brand({
  compact = false,
  showNse = true,
  href = "/",
  subtitle = "Member Services",
}: {
  compact?: boolean;
  showNse?: boolean;
  href?: string;
  subtitle?: string;
}) {
  return (
    <Link className={`brand${compact ? " brand--compact" : ""}`} href={href}>
      <span className="brand__marks" aria-hidden="true">
        <Image alt="" height={52} priority src="/brand/nimena-logo.webp" width={52} />
        {showNse && <><span className="brand__rule" /><Image alt="" height={46} priority src="/brand/nse-logo.svg" width={46} /></>}
      </span>
      <span className="brand__copy">
        <strong>NIMENA</strong>
        {!compact && <small>{subtitle}</small>}
      </span>
    </Link>
  );
}
