import { site } from "@/lib/site";
import { DownloadButton } from "./DownloadButton";
import { Logo } from "./Logo";

export function Footer() {
  return (
    <>
      <section className="relative overflow-hidden border-t border-line">
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-x-0 -bottom-48 mx-auto h-96 max-w-3xl rounded-full opacity-30 blur-3xl ember-screen"
        />
        <div className="relative mx-auto max-w-3xl px-5 py-24 text-center">
          <h2 className="text-3xl font-semibold tracking-tight text-balance sm:text-5xl">
            Stop leaving secrets on the clipboard.
          </h2>
          <div className="mt-8">
            <DownloadButton large />
          </div>
          {site.brewCommand && <p className="mt-4 font-mono text-sm text-muted">{site.brewCommand}</p>}
        </div>
      </section>
      <footer className="border-t border-line">
        <div className="mx-auto flex max-w-5xl flex-col items-center justify-between gap-3 px-5 py-8 text-sm text-muted sm:flex-row">
          <span className="flex items-center gap-2">
            <Logo size={20} />
            {site.name} · {new Date().getFullYear()}
          </span>
          <nav className="flex gap-5">
            {site.githubUrl && (
              <a href={site.githubUrl} className="hover:text-ink">GitHub</a>
            )}
            <a href="#privacy" className="hover:text-ink">Privacy</a>
            <a href="#faq" className="hover:text-ink">FAQ</a>
          </nav>
        </div>
      </footer>
    </>
  );
}
