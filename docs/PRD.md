# Clipboard secrets guard: PRD

Dec 14, 2026 · Ayaan

> Transcribed from `Clipboard secrets guard PRD.pdf`. That PDF is the source; if the two disagree, the PDF wins.

## Overview

Clipboard secrets guard is a macOS menu bar app that spots API keys, tokens and private keys the moment they are copied, wipes them from the clipboard after a short timer, and warns before they are pasted into the wrong app. "Clipboard secrets guard" is a working name.

**Problem.** Developers copy secrets all day: env vars, bot tokens, database URLs, SSH keys. The clipboard holds them until the next copy, Universal Clipboard can sync them to nearby devices, and clipboard-history tools may keep them indefinitely. One stray paste into a chat, a search bar or an AI prompt leaks them.

**Goals**

- Detect common secret formats on copy, targeting under 50 ms from copy to flag.
- Clear a flagged secret after a configurable timeout (default 30 s) without clobbering a newer copy.
- Warn before a flagged secret is pasted into an app the user has not allowlisted.
- Run fully offline and never store or transmit clipboard contents.
- Stay near-invisible: idle CPU under 1%, no Dock icon.

**Non-goals**

- Not a password manager or an enterprise data-loss-prevention product.
- No scanning of files or git history; tools such as gitleaks already cover that.
- No cloud sync, accounts or telemetry.
- No blocking of pastes made through menus or drag-and-drop in v1.

## Users and key scenarios

The primary user is a developer or sysadmin who handles credentials by hand and shares some with teammates over chat. Secondary users are students and hobbyists running their own servers and bots.

| Scenario | Expected behaviour |
| --- | --- |
| Copy a GitHub token from a settings page | Menu bar icon changes state, a countdown starts, the clipboard is cleared at 30 s |
| Copy a token, then press Cmd+V in Discord | A small panel asks: allow once, always allow here, or cancel and clear |
| Copy a PEM private key, paste into the terminal | Terminal is allowlisted, so the paste goes through silently |
| Copy a password from a password manager | Entry is marked concealed by the manager; the app respects that and stays quiet |
| A normal string is flagged by mistake | One click on "Not a secret" teaches the app to ignore that value for the session |

## Functional requirements

**Must have for v1**

- **F1 Detection.** Match known token formats by prefix and shape: AWS access keys, GitHub tokens, Slack tokens, Stripe keys, Anthropic and OpenAI keys, JWTs, PEM private-key blocks, and database URLs that embed a password.
- **F2 Generic fallback.** Flag high-entropy strings and `KEY=value` lines whose key name contains token, secret, password or api_key.
- **F3 Auto-clear.** Clear the clipboard after the timeout, only if its change count still matches the flagged copy.
- **F4 Status.** Menu bar icon shows idle, armed with a countdown, or cleared; the menu has a "Clear now" action.
- **F5 Paste guard.** On Cmd+V with a flagged secret on the clipboard, check the frontmost app against the allowlist and show the warning panel if it is not on it.
- **F6 Allowlist.** Per-app rules keyed by bundle identifier, editable in a small settings window.
- **F7 Respect concealed copies.** Skip items that carry the `org.nspasteboard.ConcealedType` marker.
- **F8 Launch at login** and a global pause toggle.

**Later**

- **F9 Custom patterns.** User-defined regexes and per-pattern timeouts.
- **F10 Redacted history.** A local, in-memory log of events (time, pattern name, source and target app) with no secret values.
- **F11 Source-app rules.** Different timeouts depending on where the copy came from.
- **F12 Shortcuts and CLI.** A command to arm or clear from scripts.

## Non-functional requirements and privacy model

The app handles secrets, so its own privacy rules matter more than its features.

- **Memory only.** Clipboard contents are never written to disk, logs, crash reports or the pasteboard of another app. Event history stores pattern names, never values.
- **No network.** The app requests no network entitlement and makes no outbound connections.
- **Least privilege.** Ask for Input Monitoring or Accessibility only when the user turns on the paste guard; detection and auto-clear work without either.
- **Performance.** Idle CPU under 1%, polling interval about 250 ms, detection under 50 ms for clipboard text up to 64 KB. Larger copies are skipped.
- **Reliability.** If the app crashes while a secret is armed, it clears the clipboard on next launch only if the change count is unchanged.
- **Accessibility.** Every warning is keyboard-operable and works with VoiceOver.
- **Platform.** macOS 14 and later on Apple silicon and Intel; confirm the floor in Milestone 0.

**Threat model.** The app reduces accidental exposure: wrong-window pastes, lingering clipboard contents and sync to other devices. It does not stop malware that already reads the pasteboard, a user who pastes on purpose into an allowlisted app, or a secret that is typed, screenshotted or dragged.

## Technical approach and stack

No stack is mandatory on macOS. Any language that can call AppKit and the event APIs works, so Rust with GPUI is possible. A Rust detection core with a thin Swift shell fits this app best, because the UI is only a menu and one small panel.

**Pipeline**

1. Poll the pasteboard change count; on a change, read text unless the item is marked concealed.
2. Run the detector (prefix rules, then entropy and key-name heuristics) and record the source app.
3. If flagged, arm: update the icon and start the clear timer.
4. On Cmd+V, compare the frontmost app with the allowlist; warn or let it pass.
5. On timeout or "Clear now", clear the pasteboard if the change count still matches.

**Platform APIs**

| Need | API |
| --- | --- |
| Notice a new copy | Poll `NSPasteboard.general.changeCount`; macOS offers no change notification |
| Respect password managers | Skip items with the `org.nspasteboard.ConcealedType` type |
| Source and target app | `NSWorkspace.shared.frontmostApplication` and its bundle identifier |
| Paste intent | `CGEventTap` on Cmd+V; listen-only needs Input Monitoring, holding the paste needs an active tap and Accessibility |
| Warning UI | Borderless `NSPanel` near the cursor |
| Launch at login | `SMAppService` |

**Stack options**

| Option | Fit | Main catch |
| --- | --- | --- |
| Swift with SwiftUI and AppKit | Best fit: menu bar, permissions, notifications and login items are first-party | Apple-only, which is fine here |
| Rust with GPUI | Works for the UI and renders on Metal | GPUI is Zed's framework and its API still changes; menu bar item, permissions and notifications still need AppKit calls through `objc2`; check its accessibility support |
| Rust core with Swift shell | Detector, policy and timers in Rust, exposed through UniFFI; Swift owns the OS surfaces | Two languages and a build bridge |
| Tauri | Rust backend and tray support | A web view is heavy for a tiny utility, and the pasteboard still needs native calls |

**Recommendation.** Build the Rust core with a Swift shell. The detector gets fast tests and fuzzing, and the portfolio story is stronger. Choose pure Swift if speed to v1 matters more. Distribute outside the Mac App Store with Developer ID signing and notarization, since sandboxing likely conflicts with keystroke monitoring.

## Milestones, success metrics and risks

**Milestones**

1. **M0 Spike.** Confirm pasteboard polling, concealed-type handling and Cmd+V detection on the oldest and newest macOS versions you support.
2. **M1 Detect and clear.** Detector with tests, menu bar icon, auto-clear. No special permissions.
3. **M2 Paste guard.** Event tap, allowlist, warning panel, permission onboarding.
4. **M3 Polish and ship.** Settings, launch at login, signing, notarization, a landing page and a signed DMG.

**Success metrics**

- Under 1% false positives on a labelled set of ordinary copied text.
- At least 95% recall on a test corpus of the token formats in F1.
- Idle CPU under 1% over a full workday.

**Risks**

- **Pasteboard privacy changes.** Recent macOS releases added controls on programmatic pasteboard reads that can trigger a system prompt. Verify behaviour on current macOS in M0.
- **Permission friction.** The paste guard needs Input Monitoring or Accessibility, and users may decline. Detection and clearing must stay useful without it.
- **Clipboard managers.** Tools such as Raycast, Maccy or Alfred may store a secret before this app clears it; they should honour the concealed marker.
- **False positives.** Long hashes and UUIDs look like secrets; start with prefix rules and add entropy checks only if tests allow.

**Open questions**

- [ ] Lowest macOS version to support?
- [ ] Should the paste guard hold the keystroke, or only warn afterwards?
- [ ] Open source from day one, and under which licence?
- [ ] Final product name?
