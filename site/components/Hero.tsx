import { site } from "@/lib/site";
import { Demo } from "./Demo";
import { DownloadButton } from "./DownloadButton";
import { Logo } from "./Logo";

export function Hero() {
  return (
    <section id="top" className="relative overflow-hidden">
      {/* Ember glow behind the headline, like the icon's screen. */}
      <div
        aria-hidden="true"
        className="pointer-events-none absolute inset-x-0 -top-40 mx-auto h-[36rem] max-w-4xl rounded-full opacity-35 blur-3xl ember-screen"
      />
      <div className="relative mx-auto max-w-5xl px-5 pt-16 pb-20 sm:pt-24">
        <div className="mx-auto max-w-3xl text-center">
          <Logo size={112} className="mx-auto drop-shadow-[0_20px_40px_rgba(255,138,92,0.25)]" />
          <h1 className="mt-8 text-5xl font-semibold tracking-tight text-balance sm:text-7xl">
            Your clipboard <span className="ember-text">forgets</span> secrets.
          </h1>
          <p className="mx-auto mt-6 max-w-2xl text-lg text-muted text-pretty">{site.description}</p>

          <div className="mt-8 flex flex-col items-center gap-4">
            <DownloadButton large />
            {site.brewCommand && (
              <code className="rounded-lg border border-line bg-raised px-4 py-2 font-mono text-sm text-muted">
                {site.brewCommand}
              </code>
            )}
            <p className="text-sm text-muted">
              {site.minMacOS} · Apple silicon and Intel · No network access
            </p>
          </div>
        </div>

        <p className="mt-16 mb-4 text-center text-sm text-muted">Go on, copy a token.</p>
        <div id="demo">
          <Demo />
        </div>
      </div>
    </section>
  );
}
