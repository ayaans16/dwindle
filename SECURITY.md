# Security policy

## Report a vulnerability

Please don't open a public issue. [Report it privately on GitHub](https://github.com/ayaans16/dwindle/security/advisories/new) instead; only you and the maintainer can see the report.

Include:

- the Dwindle version (**Settings → About**) and your macOS version
- the steps to reproduce it
- what an attacker, or an accident, could expose

> [!CAUTION]
> Never include a real key, token or password, even in a private report. Use a made-up one with the same prefix and length. If a real secret has already leaked, revoke it with the service that issued it first.

Dwindle is maintained by one person, so replies can take a few days. Fixes ship in a new release, and you'll be credited in its notes unless you'd rather not be.

## Supported versions

Only the [latest release](https://github.com/ayaans16/dwindle/releases/latest) gets security fixes.

## What counts

Dwindle promises a few things. Anything that breaks one is a vulnerability:

- Clipboard contents are never written to disk, logs or crash reports.
- Dwindle makes no network connections.
- With Paste Guard on, a flagged secret pasted with ⌘V into an app that isn't allowed is held until you choose.
- A flagged secret is cleared when its timer ends, unless you've copied something newer.

So is a copied text that crashes or hangs Dwindle, or a way for another app to turn its protection off without you knowing.

## What doesn't

These are known limits rather than vulnerabilities:

- pastes through the Edit menu or drag and drop
- secrets you type or screenshot
- a clipboard manager that saves a copy before Dwindle clears it
- malware that already reads your clipboard

A secret format Dwindle misses, or ordinary text it flags by mistake, is a normal bug. [Open a detection issue](https://github.com/ayaans16/dwindle/issues/new?template=detection.yml), with a made-up example.
