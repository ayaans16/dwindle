export type Phase = "idle" | "armed" | "cleared";

/** Line drawings of the three menu bar states the app shows:
 *  a clipboard while watching, a key while armed, a shield with a tick once cleared. */
export function MenuBarIcon({ phase, size = 16 }: { phase: Phase; size?: number }) {
  const common = {
    width: size,
    height: size,
    viewBox: "0 0 24 24",
    fill: "none",
    stroke: "currentColor",
    strokeWidth: 1.8,
    strokeLinecap: "round" as const,
    strokeLinejoin: "round" as const,
    "aria-hidden": true,
  };
  if (phase === "armed") {
    return (
      <svg {...common}>
        <circle cx="8" cy="15" r="4.5" fill="currentColor" stroke="none" />
        <path d="M11.2 11.8 19.5 3.5M16.5 6.5l2.5 2.5M14 9l2 2" />
      </svg>
    );
  }
  if (phase === "cleared") {
    return (
      <svg {...common}>
        <path d="M12 2.8 4.5 5.6v5.6c0 4.6 3.1 8.4 7.5 10 4.4-1.6 7.5-5.4 7.5-10V5.6Z" />
        <path d="m8.6 12.2 2.4 2.4 4.6-4.8" />
      </svg>
    );
  }
  return (
    <svg {...common}>
      <rect x="7.5" y="5.5" width="12" height="15" rx="2.5" />
      <path d="M4.5 16.5V5a2.5 2.5 0 0 1 2.5-2.5h8.5" />
    </svg>
  );
}
