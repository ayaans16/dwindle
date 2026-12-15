/** The app icon (ember sparkle in a dark bezel). */
export function Logo({ size = 24, className = "" }: { size?: number; className?: string }) {
  return (
    // eslint-disable-next-line @next/next/no-img-element
    <img src="/icon.png" width={size} height={size} alt="" aria-hidden="true" className={className} />
  );
}
