const items = [
  {
    q: "Does Dwindle read everything I copy?",
    a: "It checks each new text copy in memory against known secret formats and moves on. Nothing is stored or sent anywhere. Copies over 64 KB are skipped.",
  },
  {
    q: "What permissions does it need?",
    a: "None for detection and auto-clear. The paste guard is off until you turn it on; then it asks for Accessibility, which it needs to hold a ⌘V while you decide.",
  },
  {
    q: "What about my password manager?",
    a: "Managers mark what they copy as concealed. Dwindle respects that marker and leaves those items alone, since the manager already clears them.",
  },
  {
    q: "Clipboard managers like Raycast or Maccy?",
    a: "A clipboard manager can store a secret before Dwindle clears it. Check that yours ignores concealed items, or exclude the apps you copy secrets from.",
  },
  {
    q: "What can it not stop?",
    a: "Pastes through menus or drag and drop, secrets you type or screenshot, and malware that already reads your clipboard.",
  },
  {
    q: "Can I add my own patterns?",
    a: "Not yet. Custom patterns are planned for a later release, along with per-source timeouts.",
  },
  {
    q: "How do I uninstall it?",
    a: "Quit it from the menu bar and drag it to the Trash. Nothing is left on disk because nothing was stored.",
  },
];

export function Faq() {
  return (
    <section id="faq" className="mx-auto max-w-3xl px-5 py-20">
      <h2 className="text-3xl font-semibold tracking-tight sm:text-4xl">Questions</h2>
      <div className="mt-8 divide-y divide-line border-y border-line">
        {items.map((item) => (
          <details key={item.q} className="group py-4">
            <summary className="flex cursor-pointer items-center justify-between gap-4 font-medium">
              {item.q}
              <span className="text-ember transition-transform group-open:rotate-45">+</span>
            </summary>
            <p className="mt-3 text-sm leading-relaxed text-muted">{item.a}</p>
          </details>
        ))}
      </div>
    </section>
  );
}
