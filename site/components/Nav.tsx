import { site } from "@/lib/site";
import { DownloadButton } from "./DownloadButton";
import { Logo } from "./Logo";

export function Nav() {
  return (
    <header className="sticky top-0 z-20 border-b border-line/70 bg-night/75 backdrop-blur">
      <div className="mx-auto flex h-14 max-w-5xl items-center justify-between px-5">
        <a href="#top" className="flex items-center gap-2.5 font-semibold tracking-tight">
          <Logo size={26} />
          {site.name}
        </a>
        <nav className="flex items-center gap-5 text-sm text-muted">
          <a href="#features" className="hidden hover:text-ink sm:inline">Features</a>
          <a href="#privacy" className="hidden hover:text-ink sm:inline">Privacy</a>
          <a href="#faq" className="hidden hover:text-ink sm:inline">FAQ</a>
          {site.githubUrl && (
            <a href={site.githubUrl} className="hidden hover:text-ink sm:inline">GitHub</a>
          )}
          <DownloadButton />
        </nav>
      </div>
    </header>
  );
}
