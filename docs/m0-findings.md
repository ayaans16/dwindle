# M0 findings: pasteboard polling and privacy

_Recorded before the app was renamed from Clippy to Dwindle; names and bundle ids below are the ones used in the test._

Recorded 2026-12-14 on macOS 26.6.2 (25G83), Apple silicon, Xcode SDK 27.2, Swift 6.4.2.

## Setup

- Spike: `app/Sources/ClippySpike/main.swift`, bundled by `app/scripts/bundle-spike.sh` into `app/build/ClippySpike.app` (bundle id `dev.clippy.spike`, `LSUIElement`, ad-hoc signed).
- Launched with `open` so macOS attributes pasteboard access to the spike's own bundle, not to the terminal or app that started it. A bare SwiftPM binary run from a shell has no bundle id, so its privacy decisions land on the parent process.
- Polls `NSPasteboard.general.changeCount` every 250 ms. On each change it prints the change count, the type identifiers, whether `org.nspasteboard.ConcealedType` is present, the frontmost app's bundle id and `NSPasteboard.accessBehavior`. It never prints contents.
- `--probe-read` also calls `string(forType: .string)` on non-concealed copies and prints only `text`/`nil` and the elapsed time.
- `--log-file <path>` makes the spike append each line to that file itself. Lines hold metadata only.
- Copies were made with `pbcopy` (fake strings) and a small script that writes a fake string plus the concealed marker, as password managers do.

## Results

| Check | Result |
| --- | --- |
| `changeCount` polling at 250 ms | Every copy was seen on the next tick. No missed or duplicate changes. |
| Reading `changeCount` and `types` | Never prompts, under any `accessBehavior`. Metadata-only polling is free. |
| Concealed marker | Shows up in `types` as `org.nspasteboard.ConcealedType` next to `public.utf8-plain-text`. Detectable without reading contents. |
| Frontmost app | `NSWorkspace.shared.frontmostApplication?.bundleIdentifier` works with no permission. Note: with `pbcopy` this is whatever app is in front, not the process that copied. |
| `accessBehavior` on a fresh bundle | Reported `alwaysAllow`, even though the bundle had never run before. The SDK header says a never-prompted app should report `default`. |
| Content read, default system behaviour | `string(forType:)` returned text in 0.6 ms. No prompt. |
| Content read, privacy preview on | With `defaults write dev.clippy.spike EnablePasteboardPrivacyDeveloperPreview -bool yes`, `accessBehavior` started as `default`. The first read **blocked the main thread for 4.2 s** while the system alert was up, then returned text once it was allowed. Afterwards `accessBehavior` was `ask`. |
| Next reads under `ask` | Prompted again every time. Over seven gated reads, each blocked until a person clicked Allow (1.4 s to 4.2 s, which was the click time) and then returned text. `ask` means an alert on every programmatic read. The behaviour stayed `ask` after each Allow; it did not switch to `alwaysAllow`. |
| Frontmost app while the alert is up | Once, a copy landed while the alert had focus and the frontmost bundle id was `dev.clippy.spike` itself. A source-app check must ignore our own bundle id. |
| Read when denied | **Not tested.** Every alert in these runs was answered with Allow. |

The preview key was removed afterwards (`defaults delete dev.clippy.spike EnablePasteboardPrivacyDeveloperPreview`). The spike may still be listed under System Settings > Privacy & Security > Paste from Other Apps with "Ask".

## What this means for the app

1. **Today, on this machine, nothing prompts.** Polling, concealed detection and reading text all work silently.
2. **The alert is coming, and it is per read.** Under `ask`, every `string(forType:)` call shows an alert and blocks the calling thread until it is answered. Reading on every copy would be unusable, so the app cannot depend on reading being free.
3. **Never read on the main thread.** A gated read stalls the caller for seconds. Do the read off the main thread so the menu bar and timers keep working.
4. **Check concealed before reading.** `types` is free, so the concealed skip costs nothing and avoids a prompt entirely for password-manager copies.
5. **Onboarding should steer users to "Always Allow"** in System Settings > Privacy & Security > Paste from Other Apps, and the app should read `accessBehavior` to show a state when it is `ask` or `alwaysDeny`.
6. **Worth evaluating in M1:** `detectPatterns(for:)` / `detectValues(for:)` are documented as not triggering the alert, but they only know Apple's fixed patterns (links, emails, numbers and so on), not our token formats. They cannot replace our detector.

## Still open for M0

- **Denied read.** Two ways to run it:
  1. Alert: `defaults write dev.clippy.spike EnablePasteboardPrivacyDeveloperPreview -bool yes`, then `open -n app/build/ClippySpike.app --args --probe-read --log-file /tmp/spike.log`, copy something, click "Don't Allow".
  2. No alert: set ClippySpike to "Deny" in System Settings > Privacy & Security > Paste from Other Apps, then run the same command and copy something.

  For each, record whether `string(forType:)` returns `nil`, how long it blocks, and what `accessBehavior` becomes. Remove the preview key afterwards with `defaults delete dev.clippy.spike EnablePasteboardPrivacyDeveloperPreview`.
- **Cmd+V detection.** The PRD lists it under M0, but it needs an event tap and Input Monitoring or Accessibility, and this pass deliberately stopped short of the paste guard.
- **Oldest supported macOS.** Only macOS 26.6.2 was tested. `accessBehavior` exists from macOS 15.4; the spike builds for macOS 14 and guards the call with `#available`. Running it on macOS 14 is still needed to confirm the floor.
- **Why `alwaysAllow` on a fresh bundle.** It may be a machine-wide setting. Check System Settings > Privacy & Security > Paste from Other Apps.
