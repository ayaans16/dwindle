"use client";

import { useEffect, useState } from "react";
import { MenuBarIcon, type Phase } from "./MenuBarIcon";

type App = { id: string; name: string; initial: string; trusted: boolean };

const TOKEN = "ghp_EXAMPLE0000000000000000000000000000";
const START = 15;

const startingApps: App[] = [
  { id: "terminal", name: "Terminal", initial: ">_", trusted: true },
  { id: "chat", name: "Discord", initial: "D", trusted: false },
  { id: "browser", name: "Safari", initial: "S", trusted: false },
];

export function Demo() {
  const [phase, setPhase] = useState<Phase>("idle");
  const [left, setLeft] = useState(START);
  const [apps, setApps] = useState(startingApps);
  const [warn, setWarn] = useState<App | null>(null);
  const [note, setNote] = useState("Copy the token, then try pasting it somewhere.");

  useEffect(() => {
    if (phase !== "armed" || warn) return; // the real app never clears while a paste is held
    const id = setInterval(() => setLeft((n) => n - 1), 1000);
    return () => clearInterval(id);
  }, [phase, warn]);

  useEffect(() => {
    if (phase === "armed" && left <= 0) {
      setPhase("cleared");
      setNote("Timer ran out. Dwindle cleared the clipboard.");
    }
  }, [phase, left]);

  function copy() {
    setPhase("armed");
    setLeft(START);
    setWarn(null);
    setNote("Copied. Dwindle flagged a GitHub token and started the timer.");
  }

  function clearNow() {
    setPhase("cleared");
    setWarn(null);
    setNote("Cleared on request.");
  }

  function paste(app: App) {
    if (phase === "idle") return setNote("Nothing on the clipboard yet. Copy the token first.");
    if (phase === "cleared") return setNote(`Pasted into ${app.name}: nothing. The clipboard is empty.`);
    if (app.trusted) return setNote(`Pasted into ${app.name}. It is on your allowlist, so no warning.`);
    setWarn(app);
  }

  function allowOnce() {
    if (!warn) return;
    setNote(`Pasted into ${warn.name} once, on your say-so. Next time it asks again.`);
    setWarn(null);
  }

  function alwaysAllow() {
    if (!warn) return;
    setApps((list) => list.map((a) => (a.id === warn.id ? { ...a, trusted: true } : a)));
    setNote(`Pasted into ${warn.name}, and added it to your allowlist.`);
    setWarn(null);
  }

  function cancelAndClear() {
    setPhase("cleared");
    setWarn(null);
    setNote("Paste cancelled and clipboard cleared.");
  }

  function reset() {
    setPhase("idle");
    setLeft(START);
    setApps(startingApps);
    setWarn(null);
    setNote("Copy the token, then try pasting it somewhere.");
  }

  const iconColor = phase === "armed" ? "text-armed" : phase === "cleared" ? "text-cleared" : "text-ink/70";
  const status = phase === "armed" ? `${Math.max(left, 0)}s` : "";
  const statusLabel =
    phase === "armed"
      ? `GitHub token on the clipboard, clearing in ${Math.max(left, 0)} seconds`
      : phase === "cleared"
        ? "Clipboard cleared"
        : "Watching the clipboard";

  return (
    <div className="relative overflow-hidden rounded-[22px] bg-bezel p-2 shadow-2xl shadow-black/60 ring-1 ring-white/10">
      <div className="relative overflow-hidden rounded-2xl bg-night ring-1 ring-black/60">
        {/* Menu bar */}
        <div className="flex items-center justify-between border-b border-white/10 bg-white/[0.04] px-4 py-2 text-xs text-ink/60">
          <div className="flex gap-4">
            <span className="font-semibold text-ink/85">Terminal</span>
            <span className="hidden sm:inline">Shell</span>
            <span className="hidden sm:inline">Edit</span>
            <span className="hidden sm:inline">View</span>
          </div>
          <div className="flex items-center gap-2">
            <span className={`flex items-center gap-1 ${iconColor}`} role="status" aria-label={statusLabel}>
              <MenuBarIcon phase={phase} size={15} />
              {status && <span className="font-mono tabular-nums">{status}</span>}
            </span>
            {phase === "armed" && (
              <button
                onClick={clearNow}
                className="rounded bg-white/10 px-2 py-0.5 text-[11px] text-ink/80 hover:bg-white/20"
              >
                Clear Now
              </button>
            )}
          </div>
        </div>

        <div className="grid gap-4 p-4 md:grid-cols-2 md:p-6">
          <div className="rounded-xl bg-white/[0.04] p-4 ring-1 ring-white/10">
            <p className="text-xs uppercase tracking-wider text-ink/40">1. Copy</p>
            <p className="mt-3 text-sm text-ink/70">New personal access token</p>
            <code className="mt-2 block break-all rounded-lg bg-black/50 px-3 py-2 font-mono text-xs text-glow">
              {TOKEN}
            </code>
            <button onClick={copy} className="ember-button mt-4 w-full rounded-lg px-3 py-2 text-sm font-semibold">
              Copy token
            </button>
          </div>

          <div className="rounded-xl bg-white/[0.04] p-4 ring-1 ring-white/10">
            <p className="text-xs uppercase tracking-wider text-ink/40">2. Paste into</p>
            <div className="mt-3 space-y-2">
              {apps.map((app) => (
                <button
                  key={app.id}
                  onClick={() => paste(app)}
                  className="flex w-full items-center justify-between rounded-lg bg-black/40 px-3 py-2 text-left text-sm hover:bg-black/60"
                >
                  <span>{app.name}</span>
                  <span className={`font-mono text-[11px] ${app.trusted ? "text-cleared/80" : "text-ink/40"}`}>
                    {app.trusted ? "allowlisted" : "not allowlisted"}
                  </span>
                </button>
              ))}
            </div>
          </div>
        </div>

        <div className="flex items-center justify-between gap-4 border-t border-white/10 px-4 py-3 md:px-6">
          <p className="text-sm text-ink/70" aria-live="polite">
            {note}
          </p>
          {phase !== "idle" && (
            <button onClick={reset} className="shrink-0 text-xs text-ink/40 hover:text-ink/70">
              Start over
            </button>
          )}
        </div>

        {warn && (
          <div className="absolute inset-0 flex items-center justify-center bg-black/60 p-4 backdrop-blur-sm">
            <div
              role="alertdialog"
              aria-label={`Paste GitHub token into ${warn.name}?`}
              className="pop w-full max-w-sm rounded-xl bg-raised p-5 text-center shadow-2xl ring-1 ring-white/15"
            >
              <div className="mx-auto flex h-12 w-12 items-center justify-center rounded-xl bg-white/10 font-mono text-lg font-semibold text-ink">
                {warn.initial}
              </div>
              <p className="mt-3 text-sm font-semibold text-ink">Paste GitHub token into {warn.name}?</p>
              <p className="mt-1.5 text-xs leading-relaxed text-ink/60">
                A secret is on the clipboard and {warn.name} isn&apos;t on your allowed list. Dwindle held this
                paste.
              </p>
              <div className="mt-4 flex flex-col gap-2">
                <button
                  autoFocus
                  onClick={cancelAndClear}
                  className="ember-button rounded-lg px-3 py-1.5 text-sm font-semibold"
                >
                  Cancel and Clear
                </button>
                <button
                  onClick={alwaysAllow}
                  className="rounded-lg bg-white/10 px-3 py-1.5 text-sm text-ink hover:bg-white/20"
                >
                  Always Allow in {warn.name}
                </button>
                <button
                  onClick={allowOnce}
                  className="rounded-lg bg-white/10 px-3 py-1.5 text-sm text-ink hover:bg-white/20"
                >
                  Allow Once
                </button>
              </div>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
