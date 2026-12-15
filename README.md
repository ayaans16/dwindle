<p align="center">
  <img src="app/Resources/AppIcon.png" alt="" width="128" height="128">
</p>

<h1 align="center">Dwindle</h1>

<p align="center">
  Your clipboard forgets secrets.
</p>

<p align="center">
  <a href="https://github.com/ayaans16/dwindle/releases/latest"><b>Download</b></a>
  &nbsp;·&nbsp;
  <a href="#what-it-catches">What it catches</a>
  &nbsp;·&nbsp;
  <a href="#privacy">Privacy</a>
  &nbsp;·&nbsp;
  <a href="#status">Status</a>
  &nbsp;·&nbsp;
  <a href="#build">Build</a>
</p>

Dwindle is a menu bar app for Mac that spots API keys, tokens and private keys when you copy them, clears them from the clipboard after 30 seconds, and holds a ⌘V before a secret lands in an app you haven't trusted. The detector is a small Rust library with no OS calls; the app around it is Swift and AppKit. No network code, no telemetry, and nothing it sees is written anywhere.

> [!NOTE]
> [Download the latest release](https://github.com/ayaans16/dwindle/releases/latest), open the DMG and drag Dwindle to Applications. It is notarized by Apple and runs on Apple silicon and Intel. You can also [build it from source](#build).

## How it works

1. **Copy.** Dwindle checks every new text copy in memory, about four times a second, against known secret formats and notes which app it came from. Copies over 64 KB, and items a password manager marks as concealed, are skipped.
2. **Armed.** The menu bar icon turns into a key with a countdown. The menu has **Clear Now**.
3. **Paste or expire.** Paste into a trusted app and nothing happens. Paste into any other app and Dwindle holds the paste and asks:

   | Button | Key | What it does |
   |---|---|---|
   | Cancel and Clear | Return or Escape | Drops the paste and empties the clipboard |
   | Always Allow in *app* | ⌘A | Pastes, and adds the app to the allowlist |
   | Allow Once | ⌘O | Pastes this time only |

   If nothing is pasted, the clipboard empties when the timer ends, and the icon shows a shield for a few seconds. A newer copy is never cleared: Dwindle only clears the copy it flagged.

Terminals and code editors are trusted out of the box (Terminal, iTerm2, Ghostty, WezTerm, Warp, kitty, Alacritty, Xcode, VS Code, Cursor, Zed, Sublime Text, Android Studio and the JetBrains IDEs). Add, remove or reset them under **Settings → Allowed Apps**.

From the menu you can also **Pause** Dwindle for 15 minutes, an hour or until you resume, turn on **Launch at Login**, and open **Settings** (⌘,) to change the timer (10 seconds to 5 minutes). A pause stops new detection and the paste guard, but a secret copied before it still clears on time. Lost the menu bar icon? Open Dwindle again and Settings appears.

> [!IMPORTANT]
> Detection and auto-clear need no permissions. The paste guard is off until you turn it on from the menu, and then it asks for **Accessibility**, which macOS requires to hold a keystroke while you decide. Dwindle never asks for it otherwise.

## What it catches

| Secret | Matched by |
|---|---|
| PEM private keys | `-----BEGIN … PRIVATE KEY-----` followed by key material |
| GitHub tokens | `ghp_`, `gho_`, `ghu_`, `ghs_`, `ghr_` + 36 characters; fine-grained `github_pat_…` |
| AWS access key IDs | `AKIA`, `ASIA`, `ABIA`, `ACCA` + 16 characters |
| Slack tokens | `xoxb-`, `xoxp-`, `xapp-` and the other Slack token prefixes |
| Stripe live keys | `sk_live_`, `rk_live_` |
| Anthropic API keys | `sk-ant-…` |
| OpenAI API keys | `sk-proj-`, `sk-svcacct-`, `sk-admin-` and legacy `sk-` keys |
| Google API keys | `AIza` + 35 characters |
| Discord bot tokens | Three dotted parts; the first must decode to a Discord user ID |
| JSON Web Tokens | Three base64url parts, the first two starting `eyJ` |
| Database URLs with a password | `postgres://user:pass@…`, and MySQL, MongoDB, Redis, AMQP, SQL Server and others |
| Passwords and tokens in `KEY=value` lines | `DB_PASSWORD=…`, `"client_secret": "…"`, `api-key: …`, `?access_token=…`, where the name ends in token, secret, password, api key, access key or private key |

Rules match by prefix and shape, with no regular expressions, so scanning a full 64 KB copy takes under a millisecond. Each rule has tests that must match and near-misses that must not: UUIDs, git SHAs, long hashes, ordinary prose, placeholder passwords and truncated keys. Stripe test keys are left alone on purpose.

The `KEY=value` rule needs a value of 8 or more characters with a letter and a digit, and skips placeholders (`${VAR}`, `changeme`, `<your-key>`, `****`), code (`token = getToken()`, `token = user.token`) and type annotations. Across 9.7 million lines of real code, docs and headers it matched 2 lines, both badge URLs that really carry a token. A bare secret with no prefix and no name, such as an AWS secret key on its own, is still not caught.

## Privacy

- Clipboard contents stay in memory. They are never written to disk, logs or crash reports.
- No network code and no network entitlement. No accounts, analytics or telemetry.
- The log records the pattern name and the app's bundle ID, never the value. See it with:

  ```sh
  /usr/bin/log show --last 10m --info --predicate 'subsystem == "com.ayaanshaikh.dwindle"'
  ```

> [!WARNING]
> Dwindle reduces accidental exposure; it is not a security boundary. It cannot stop pastes through the Edit menu or drag and drop, secrets you type or screenshot, a clipboard manager that saves a copy first, or malware that already reads your clipboard.

## Status

| Milestone | | State |
|---|---|---|
| M0 Spike | Pasteboard polling, concealed items, privacy prompts | Done on macOS 26; [findings](docs/m0-findings.md). The denied-read case and macOS 14 are still to check |
| M1 Detect and clear | Detector, menu bar icon, auto-clear | Done |
| M2 Paste guard | Event tap, allowlist, warning panel, Accessibility onboarding | Done |
| M3 Polish and ship | Settings window, launch at login, pause, `KEY=value` fallback, signed DMG, landing page | Done; [v0.1.0](https://github.com/ayaans16/dwindle/releases/tag/v0.1.0) is out |

Decisions on the PRD's open questions are in [docs/decisions.md](docs/decisions.md); the full spec is [docs/PRD.md](docs/PRD.md).

## Build

You need macOS 14 or later, Xcode 16 or later, and Rust (stable) from [rustup](https://rustup.rs).

```sh
app/scripts/bundle-app.sh
open app/build/Dwindle.app
```

`bundle-app.sh` builds the Rust core, generates its Swift bindings with UniFFI, builds the app and writes `app/build/Dwindle.app`. Everyday builds are for your Mac's own architecture. Release DMGs are universal (Apple silicon and Intel) and need Rust's Intel target once: `rustup target add x86_64-apple-darwin`. For a universal app without the DMG, run `UNIVERSAL=1 app/scripts/bundle-app.sh`.

To make a release DMG, sign with a Developer ID and name a notarytool profile (create it once with `xcrun notarytool store-credentials`):

```sh
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=your-profile VERSION=0.1.0 app/scripts/make-dmg.sh
```

It writes `app/build/Dwindle-0.1.0.dmg`: universal, hardened runtime, timestamped, notarized and stapled.

> [!TIP]
> An ad-hoc signed build loses its Accessibility permission every time you rebuild. Sign with your own certificate and the permission sticks:
>
> ```sh
> CODESIGN_IDENTITY="Apple Development" app/scripts/bundle-app.sh
> ```

Tests and lint for the core:

```sh
cargo test --workspace
cargo clippy --workspace --all-targets -- -D warnings
cargo fmt --all -- --check
```

Shorten the 30-second timer while testing with `defaults write com.ayaanshaikh.dwindle ClearAfterSeconds -float 5`, and undo it with `defaults delete com.ayaanshaikh.dwindle ClearAfterSeconds`.

### Layout

| Folder | What's in it |
|---|---|
| [`core/`](core) | `dwindle-core`, the Rust detector, clear timer and allowlist policy. No OS calls |
| [`app/`](app) | The Swift app: menu bar, pasteboard polling, ⌘V event tap, warning panel |
| [`site/`](site) | The landing page (Next.js). `npm --prefix site ci`, then `npm --prefix site run dev` |
| [`docs/`](docs) | PRD, M0 findings, decisions |
| [`tools/uniffi-bindgen`](tools/uniffi-bindgen) | Generates the Swift bindings for the core |

## Contributing

Bug reports, missed secret formats and pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md), and please follow the [code of conduct](CODE_OF_CONDUCT.md). Found a vulnerability? [Report it privately](SECURITY.md).

> [!CAUTION]
> Never put a real key or token in an issue, test or screenshot. Make one up with the same shape.

## License

Dwindle is free software under the [GNU General Public License v3.0 or later](LICENSE). You can use, study, change and share it. If you distribute a changed version, you must release its source under the same licence.

> [!NOTE]
> The GPL's terms conflict with the Mac App Store's, so Dwindle ships as a notarized DMG instead.

Its dependencies keep their own licences (MIT, Apache-2.0, MPL-2.0 and similar), all of which are compatible with the GPL.
