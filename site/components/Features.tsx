const features = [
  {
    title: "Knows a secret when it sees one",
    body: "AWS, GitHub, Slack, Stripe, Anthropic, OpenAI, Google and Discord keys, JWTs, PEM private keys, and database URLs that carry a password.",
  },
  {
    title: "Clears itself",
    body: "Wipes the clipboard 30 seconds after you copy a secret, or anywhere from 10 seconds to 5 minutes. If you copied something new in the meantime, it leaves that alone.",
  },
  {
    title: "Paste guard",
    body: "Press ⌘V with a secret on the clipboard and Dwindle holds the paste until you decide: cancel and clear, allow once, or always allow in that app.",
  },
  {
    title: "Per-app allowlist",
    body: "Terminals and code editors are trusted out of the box. Chat apps, browsers and AI prompts get asked first.",
  },
  {
    title: "Plays nice with password managers",
    body: "Items marked concealed are skipped, so Dwindle never fights the tool that already handles them.",
  },
  {
    title: "Catches the odd ones",
    body: "Lines like DB_PASSWORD=… or \"client_secret\": \"…\" get flagged too, while placeholders, code and type names are left alone.",
  },
  {
    title: "Lives in the menu bar",
    body: "No Dock icon, no window. The icon turns into a key with a countdown while a secret is on the clipboard, then a shield once it is gone. Launches at login if you want it to.",
  },
  {
    title: "Pause when you need to",
    body: "Pause for 15 minutes, an hour or until you resume, for the days you paste secrets on purpose. Anything already flagged still clears.",
  },
];

const planned = ["Custom patterns", "Per-app timeouts", "Redacted history"];

export function Features() {
  return (
    <section id="features" className="border-t border-line bg-bezel">
      <div className="mx-auto max-w-5xl px-5 py-20">
        <h2 className="text-3xl font-semibold tracking-tight sm:text-4xl">Small app, specific job.</h2>
        <p className="mt-3 max-w-2xl text-muted">
          Dwindle does one thing: keep secrets from lingering on, or leaking from, your clipboard.
        </p>
        <div className="mt-10 grid gap-4 sm:grid-cols-2">
          {features.map((f, i) => (
            <div key={f.title} className="rounded-2xl border border-line bg-raised p-6">
              <p className="font-mono text-xs text-ember">{String(i + 1).padStart(2, "0")}</p>
              <h3 className="mt-2 text-lg font-semibold tracking-tight">{f.title}</h3>
              <p className="mt-2 text-sm leading-relaxed text-muted">{f.body}</p>
            </div>
          ))}
        </div>
        <div className="mt-8 rounded-2xl border border-dashed border-line p-6">
          <p className="font-mono text-xs text-muted">Coming next</p>
          <ul className="mt-3 flex flex-wrap gap-2">
            {planned.map((p) => (
              <li key={p} className="rounded-full border border-line px-3 py-1 text-sm text-muted">
                {p}
              </li>
            ))}
          </ul>
        </div>
      </div>
    </section>
  );
}
