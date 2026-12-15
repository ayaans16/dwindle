import { site } from "@/lib/site";

export function DownloadButton({ large = false }: { large?: boolean }) {
  const size = large ? "px-7 py-3 text-base" : "px-4 py-1.5 text-sm";
  if (!site.downloadUrl) {
    return (
      <span
        aria-disabled="true"
        className={`inline-block cursor-default rounded-full border border-ember/40 bg-ember/10 font-medium text-ember ${size}`}
      >
        {large ? "Coming soon for Mac" : "Coming soon"}
      </span>
    );
  }
  return (
    <a href={site.downloadUrl} className={`ember-button inline-block rounded-full font-semibold ${size}`}>
      {large ? "Download for Mac" : "Download"}
    </a>
  );
}
