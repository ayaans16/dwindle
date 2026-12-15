import { MenuBarIcon, type Phase } from "./MenuBarIcon";

const steps: { label: string; phase: Phase; body: string }[] = [
  {
    label: "Copy",
    phase: "idle",
    body: "You copy a token. Dwindle checks the text in memory against known formats and notes which app it came from.",
  },
  {
    label: "Armed",
    phase: "armed",
    body: "The menu bar icon turns into a key and counts down. Nothing else changes about how you work.",
  },
  {
    label: "Paste or expire",
    phase: "cleared",
    body: "Paste into a trusted app and it just works. Reach for an unlisted one and Dwindle asks first. Otherwise the clipboard empties when the timer ends.",
  },
];

export function HowItWorks() {
  return (
    <section className="mx-auto max-w-5xl px-5 py-20">
      <h2 className="text-3xl font-semibold tracking-tight sm:text-4xl">How it works</h2>
      <ol className="mt-10 grid gap-6 md:grid-cols-3">
        {steps.map((s, i) => (
          <li key={s.label} className="relative rounded-2xl border border-line bg-raised p-6">
            <div className="flex items-center gap-3">
              <span className="ember-button flex h-8 w-8 items-center justify-center rounded-full font-mono text-sm">
                {i + 1}
              </span>
              <span className={s.phase === "armed" ? "text-armed" : s.phase === "cleared" ? "text-cleared" : "text-muted"}>
                <MenuBarIcon phase={s.phase} size={18} />
              </span>
            </div>
            <h3 className="mt-4 text-lg font-semibold tracking-tight">{s.label}</h3>
            <p className="mt-2 text-sm leading-relaxed text-muted">{s.body}</p>
          </li>
        ))}
      </ol>
    </section>
  );
}
