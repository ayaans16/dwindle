const points = [
  ["Memory only", "Clipboard contents are never written to disk, logs or crash reports."],
  ["No network", "Dwindle has no network code and asks for no network access."],
  ["No telemetry", "No accounts, no analytics, nothing phoning home."],
  ["Names, not values", "The log records which pattern matched and which app was involved, never the secret."],
];

export function Privacy() {
  return (
    <section id="privacy" className="relative overflow-hidden border-y border-line">
      <div aria-hidden="true" className="absolute inset-0 opacity-20 ember-screen" />
      <div aria-hidden="true" className="absolute inset-0 bg-gradient-to-b from-night via-night/80 to-night/40" />
      <div className="relative mx-auto max-w-5xl px-5 py-20">
        <h2 className="text-3xl font-semibold tracking-tight sm:text-4xl">
          An app that handles secrets should not keep any.
        </h2>
        <dl className="mt-10 grid gap-x-10 gap-y-8 sm:grid-cols-2">
          {points.map(([term, desc]) => (
            <div key={term}>
              <dt className="font-mono text-sm text-ember">{term}</dt>
              <dd className="mt-1 text-ink/70">{desc}</dd>
            </div>
          ))}
        </dl>
        <p className="mt-10 max-w-2xl text-sm text-muted">
          Dwindle reduces accidental exposure. It cannot stop malware that already reads your clipboard, or a
          secret you type, screenshot or drag.
        </p>
      </div>
    </section>
  );
}
