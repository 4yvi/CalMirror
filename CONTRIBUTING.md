# Contributing

Thanks for helping! Bug reports, ideas and pull requests are welcome.

## Setup

Requires macOS 13+ and Xcode 14+ (Swift 5.7+).

```sh
swift build
swift test
```

## Guidelines

- Sync logic lives in `Sources/SyncCore` and must stay free of EventKit and UI so it can be tested. Add or update tests in `Tests/SyncCoreTests` for every behaviour change.
- Privacy is the core promise: personal event details must never reach the work calendar. Any change to `makeDraft` needs a test that proves it.
- Never log event titles, notes, locations or attendees.
- Keep UI strings bilingual via `tr(en, ru)`; other languages are welcome as follow-ups.
- Follow [Conventional Commits](https://www.conventionalcommits.org/) (`feat:`, `fix:`, `docs:`...), update `CHANGELOG.md` under *Unreleased*.
- Run `swiftlint` if you have it installed.

## Pull requests

1. Fork, create a branch, make your change with tests.
2. Make sure `swift test` passes.
3. Open a PR and describe what and why.

By contributing you agree that your contributions are licensed under the MIT License.
