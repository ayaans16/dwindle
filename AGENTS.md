# dwindle

macOS menu bar app that flags secrets (API keys, tokens, private keys) when they are copied, clears them from the clipboard after a timer, and warns before they are pasted into an app that is not on the user's allowlist. Full spec: `docs/PRD.md`.

## Stack

- `core/`: Rust crate `dwindle-core` holding the detector, policy and timers. No OS calls in here.
- `app/`: Swift and AppKit shell. Menu bar item, pasteboard polling, Cmd+V event tap, warning `NSPanel`, `SMAppService` login item.
- The two talk through UniFFI.
- Target macOS 14 or later. Confirm the floor during the M0 spike.
- Decisions on the PRD's open questions are recorded in `docs/decisions.md`.

## Commands

- Test: `cargo test --workspace`
- Lint: `cargo clippy --workspace --all-targets -- -D warnings`
- Format check: `cargo fmt --all -- --check`
- Run a single test: `cargo test -p dwindle-core <test_name>`
- Build the Rust core and its Swift bindings: `app/scripts/build-core.sh`. Run it after any change to `core/` and before the Swift build; it writes `app/Frameworks/DwindleCoreFFI.xcframework` and `app/Sources/DwindleCore/dwindle_core.swift` (both generated, not committed).
- Swift build: `swift build --package-path app`
- Build the app: `app/scripts/bundle-app.sh` (runs `build-core.sh`, writes `app/build/Dwindle.app`, bundle id `com.ayaanshaikh.dwindle`)
- Sign with a real identity so the paste guard's Accessibility grant survives rebuilds: `CODESIGN_IDENTITY="Apple Development" app/scripts/bundle-app.sh`. Ad-hoc builds (the default) lose the grant on every rebuild; remove and re-add Dwindle under System Settings > Privacy & Security > Accessibility.
- Release DMG: `CODESIGN_IDENTITY="Developer ID Application: <name> (<team>)" NOTARY_PROFILE=<profile> VERSION=0.1.0 app/scripts/make-dmg.sh` writes `app/build/Dwindle-<version>.dmg` (universal, hardened runtime, timestamped, notarized and stapled). Release builds need the Intel Rust target: `rustup target add x86_64-apple-darwin`; `UNIVERSAL=1 app/scripts/bundle-app.sh` builds a universal app without the DMG. Run the Intel slice under Rosetta with `open -n --arch x86_64 app/build/Dwindle.app`; test the core as Intel with `cargo test -p dwindle-core --target x86_64-apple-darwin`. With `CODESIGN_IDENTITY="Apple Development"` it builds a signed DMG for local testing only. The notary profile is created once by the user with `xcrun notarytool store-credentials <profile>`; never handle the app-specific password.
- Open Settings without the menu: run `open app/build/Dwindle.app` while Dwindle is running (reopen shows Settings). Pause state is stored as `PausedUntil` in the app's defaults.
- App icon: edit `app/Resources/AppIcon.svg`, then regenerate the PNG the bundle script uses: `swift app/scripts/render-icon.swift app/Resources/AppIcon.svg app/Resources/AppIcon.png` (WebKit renderer, keeps SVG filters and transparency).
- Landing page (`site/`, Next.js): `npm --prefix site ci`, then `npm --prefix site run dev` (port 3000) or `npm --prefix site run build`. Its colours come from the app icon; they live in `site/app/globals.css`. Set the download link in `site/lib/site.ts` once a release exists.
- Build the M0 spike: `app/scripts/bundle-spike.sh` (writes `app/build/DwindleSpike.app`, bundle id `dev.dwindle.spike`)
- Shorter clear timer for manual testing: `defaults write com.ayaanshaikh.dwindle ClearAfterSeconds -float 5`; undo with `defaults delete com.ayaanshaikh.dwindle ClearAfterSeconds`
- App logs (pattern names and bundle ids only): `/usr/bin/log show --last 10m --info --predicate 'subsystem == "com.ayaanshaikh.dwindle"'`. Use the full path: in zsh, `log` is a shell builtin.

## Rules that have no exceptions

- Clipboard contents are never written to disk, logs, crash reports or `print`/`dbg!` output. Log the pattern name and the app bundle id, never the value.
- No networking code, no network entitlement, no analytics or telemetry dependencies.
- Tests use fake tokens only (AWS's documented example key, `ghp_EXAMPLE...` style strings). Never paste a real credential into code, tests or fixtures.
- Clear the pasteboard only if `changeCount` still matches the flagged copy. A newer copy must not be clobbered.
- Skip pasteboard items that carry `org.nspasteboard.ConcealedType`.
- Ask for Input Monitoring or Accessibility only when the user turns on the paste guard. Detection and auto-clear must work without them.
- Ask before adding a dependency.

## Gotchas

- `NSPasteboard` has no change notification. Poll `changeCount` (about 250 ms).
- Recent macOS versions add pasteboard privacy controls that may prompt on programmatic reads. The M0 spike records what actually happens; write it down in `docs/m0-findings.md`.
- Skip clipboard text over 64 KB.
- Detector: prefix rules first. Add entropy heuristics only if tests show an acceptable false-positive rate. Every pattern needs positive tests and negative tests (UUIDs, git SHAs, ordinary prose, long hashes).
- Holding a paste while the warning shows needs an active event tap, which needs Accessibility. A listen-only tap needs Input Monitoring.

## Workflow

- Work one milestone at a time, in the order the PRD lists them. Stop at the end of each and show test output before starting the next.
- Run the tests and lint after every change and show the output. "Passes" without the command and its output does not count.
- I make all commits myself. Do not commit, push, or add co-author lines.

## Commit messages

Use Conventional Commits: `type(scope): summary`

- Types: feat, fix, docs, chore, build, refactor, test, perf, ci
- Scope is the area touched, e.g. `feat(api):`, `fix(cli):`, `build(deps):`
- Summary: lowercase, imperative mood ("add", not "added"), no trailing period, under ~72 chars
- Body (optional): explain *why*, wrapped at 72 chars
- Never add Co-Authored-By trailers or any AI attribution
- Don't add PR numbers like (#12); GitHub appends those on squash merge

When I ask for a commit message, give me the message only. Don't run git commit.
