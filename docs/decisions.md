# Decisions

Answers to the PRD's open questions and other choices made along the way.

| Date | Decision | Why |
| --- | --- | --- |
| 2026-12-14 | Rust core and Swift shell talk through **UniFFI 0.33**. | Planned stack; generated bindings instead of hand-written glue. |
| 2026-12-14 | Bundle id **`com.ayaanshaikh.clippy`**. The M0 spike uses `dev.clippy.spike` so test privacy decisions stay off the real app. | Privacy and permission grants are keyed by bundle id, so it must not change later. |
| 2026-12-14 | The paste guard **holds** Cmd+V until the user answers (PRD open question). | Stops the leak before it happens, matching the PRD scenario. Needs Accessibility and an active event tap. |
| 2026-12-14 | Default allowlist: **terminals and code editors** (`DEFAULT_ALLOWLIST` in `core/src/paste.rs`). | Pasting keys there is usually intended. Users can remove any entry or reset. |
| 2026-12-14 | In the warning panel, **Return and Escape both cancel and clear**. Allow Once is Cmd+O, Always Allow is Cmd+A. | Muscle memory should never leak a secret. |
| 2026-12-14 | A paste of an unknown or unscanned copy is **held until the scan finishes**, not let through. | The poll runs every 250 ms; a fast copy-then-paste would otherwise slip past. |
| 2026-12-14 | **Pause** (15 min, 1 hour, until resumed) stops new detection and the paste guard, but a secret flagged before the pause **still clears on time**. A pause survives a relaunch. | Safer if you pause by accident; pausing is for pasting secrets on purpose, not for keeping one around. |
| 2026-12-14 | F2 fallback ships as the **KEY=value rule only** (`key_value_secret`). Pure entropy detection is left for later. | KEY=value matched 2 of 9.7 million lines of real code and docs (both codecov badge tokens). Entropy alone flags hashes and IDs. |
| 2026-12-14 | Release DMG via `app/scripts/make-dmg.sh`: hardened runtime, secure timestamp, notarized when a **Developer ID** identity and a notarytool profile are present. | Only the free Apple Development certificate exists so far; the script is ready for when the paid program is joined. |
| 2026-12-14 | Opening Clippy while it runs **shows Settings**. | Menu bar apps are easy to lose behind a notch or a crowded menu bar. |
| 2026-12-14 | Release DMGs are **universal** (arm64 + x86_64); everyday builds stay native. | Intel Macs still run macOS 14 and later. The Intel slice is tested under Rosetta, where all core tests pass and the app flags and clears as on Apple silicon. |
| 2026-12-14 | Licence: **GPL-3.0-or-later** (PRD open question). | Keeps Clippy and every distributed fork open source. All dependencies (MIT, Apache-2.0, MPL-2.0, Unicode-3.0, Unlicense) are GPL-compatible. Rules out the Mac App Store, which isn't the plan anyway. |
| 2026-12-15 | Product name: **Dwindle** (PRD open question), formerly Clippy. Bundle id is now **`com.ayaanshaikh.dwindle`**, the spike's is `dev.dwindle.spike`; the crate is `dwindle-core`. | "Clippy" clashed with Microsoft's Office assistant and Rust's linter. Renamed before the first release, so no user loses settings or permissions. The rows above and the M0 findings keep the old name as history. |
