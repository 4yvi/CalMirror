# CalMirror

[![CI](../../actions/workflows/ci.yml/badge.svg)](../../actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-lightgrey)

A tiny menu bar app for macOS that keeps your **personal** and **work** calendars from double-booking you, without leaking private details.

- **Personal → work:** each personal event becomes an anonymous **"Busy"** block in the work calendar. No title, notes, location, URL or attendees leave the personal calendar.
- **Work → personal:** work events are copied in full, so your personal calendar shows everything.

[По-русски](README.ru.md)

## Why

If your work calendar is Exchange / Microsoft 365 and your personal one is Google, colleagues can't see that you are busy on your own time and book meetings over it. Sync services solve it but need OAuth access to your work account, which many companies forbid. CalMirror needs none of that.

## How it works

CalMirror uses **EventKit**. Both accounts are already added to the macOS Calendar app, which syncs them with the servers. CalMirror reads and writes through the system, so:

- no OAuth apps, tokens, passwords or admin consent;
- nothing leaves your Mac, there is no server and no telemetry;
- you pick which calendar is personal and which is work from the menu.

Every event CalMirror creates ends with a short marker `[calmirror:…]` in its notes. That marker is the only state: it separates mirrors from real events (so there are no sync loops) and links a mirror to its source. CalMirror only ever edits or deletes events that carry its marker.

Sync window: 1 week back, 1 month ahead. Runs on changes in Calendar and every 5 minutes.

## Install

1. Download `CalMirror-<version>.dmg` from [Releases](../../releases), drag **CalMirror** to **Applications**.
2. The app is not notarized (no paid Apple Developer ID), so macOS warns on first launch. Right-click the app → **Open** → **Open**. Or run once:
   ```sh
   xattr -dr com.apple.quarantine /Applications/CalMirror.app
   ```
3. Allow access to Calendars when asked.
4. Click the menu bar icon, choose the personal and the work calendar.
5. Run **Dry run** first to see what would be created, then **Sync now**.

Build it yourself instead: `swift build -c release`, or `scripts/package.sh` for a `.app`, `.dmg` and `.zip` in `dist/`.

## Menu

| Item | What it does |
|---|---|
| Personal / Corporate calendar | Which system calendars to sync |
| Personal → corporate, Corporate → personal | Enable each direction |
| Skip all-day, Skip "free" | Don't mirror all-day events or events marked as free |
| Block title | Name of the anonymous block (default "Busy") |
| Never mirror words | Personal events with these words in the title are never mirrored |
| Sync now / Dry run / Pause | Manual control |
| Launch at login | Start with macOS |
| Remove all CalMirror events | Deletes every event CalMirror created, then pauses |

## Safety

- Only events with the CalMirror marker are modified or deleted.
- If one run would delete more than 25 events, it stops and asks for confirmation.
- Declined and cancelled events are skipped.
- Logs contain no event titles or notes.

## Limitations

- The Mac must be on and logged in; syncing happens only while CalMirror runs.
- Delay equals the Calendar app's own sync delay (usually minutes).
- Recurring events are mirrored per occurrence inside the window.
- Attendees are not copied (and no invitations are ever sent).

## Development

```sh
swift build
swift test     # sync logic is covered by unit tests with an in-memory calendar
```

`SyncCore` holds the pure sync logic (no EventKit, no UI). `CalMirror` is the EventKit adapter and the SwiftUI menu. See [docs/architecture.md](docs/architecture.md) and [CONTRIBUTING.md](CONTRIBUTING.md).

## Author

<img src="docs/author.gif" width="113" align="left" alt="">

CalMirror is made by **Alexey Trofimov**.

[4yvi.ru](https://4yvi.ru) · [Other projects](https://github.com/4yvi?tab=repositories) · [Report a bug](https://github.com/4yvi/CalMirror/issues)

<br clear="left">

## License

[MIT](LICENSE)
