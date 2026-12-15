# Contributing to Dwindle

Thanks for helping. Bug reports, secret formats Dwindle misses, and pull requests are all welcome.

> [!CAUTION]
> Never put a real key, token or password in an issue, test, commit or screenshot. Make one up with the same prefix and length.

## Report something

- **A bug, a missed secret or a false alarm:** [open an issue](https://github.com/ayaans16/dwindle/issues/new/choose).
- **A vulnerability:** [report it privately](SECURITY.md).

## Make a change

For anything bigger than a small fix, open an issue first so we can agree on the approach.

1. Set up and build the app with the steps in the [README](README.md#build).
2. Make the change. After editing anything in `core/`, run `app/scripts/build-core.sh` before building the Swift app.
3. Run the checks below.
4. Open a pull request that says what changed and how you tested it.

```sh
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
swift build --package-path app
```

If you changed the landing page, also run `npm --prefix site ci` and `npm --prefix site run build`. CI runs all of these on every pull request.

The app's windows, menu and Paste Guard have no automated tests, so try those changes by hand in both light and dark mode.

## Rules for every change

- **Clipboard contents stay in memory.** Never write them to disk, logs, crash reports or debug output. Log the pattern name and the app's bundle ID only.
- **No network code**, analytics or telemetry.
- **Clear only the copy that was flagged.** If the clipboard has changed since, leave it alone.
- **Permissions only for Paste Guard.** Detection and clearing must work without any.
- **Ask before adding a dependency.**
- **No OS calls in `core/`.** They belong in the Swift app.

## Add a secret format

Patterns live in [`core/src/detector.rs`](core/src/detector.rs), and their tests in [`core/tests/detector.rs`](core/tests/detector.rs).

- Match on a distinctive prefix and shape. There are no regular expressions or entropy guesses.
- Link the service's documentation for the format in your pull request, if it has any.
- Add examples that must match, and near-misses that must not: too short, wrong characters, or part of a longer word.
- Split fake tokens with `concat!("ghp_", "…")`. Otherwise GitHub's secret scanning may flag them as real.

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org), in lowercase and the imperative: `feat(core): detect gitlab tokens`. Common types are `feat`, `fix`, `docs`, `test`, `refactor`, `build`, `ci` and `chore`.

## Licence

Dwindle is licensed under [GPL-3.0-or-later](LICENSE), and contributions are accepted under the same licence.
