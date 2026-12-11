# Architecture

```
Sources/SyncCore    pure logic: models, marker, SyncEngine (no EventKit, no UI)
Sources/CalMirror   EventKitStore (adapter), SyncController (state, triggers), SwiftUI menu
Tests/SyncCoreTests engine tests on an in-memory calendar
```

## Data flow

1. `SyncController` fires on `EKEventStoreChanged`, a 5-minute timer, a settings change, or a menu action.
2. `SyncEngine.run` reads both calendars for the window through `EventStoring`.
3. For each direction it builds a plan (create, update, delete) and applies it through `EventStoring`.

## Mirrors and the marker

Every created event gets `[calmirror:<dir>:<hash>]` appended to its notes. `dir` is `p2c` or `c2p`, `hash` is FNV-1a of the source occurrence key (`eventIdentifier@startTimestamp`).

- Events with a marker are never treated as sources, so a mirror is never mirrored back (no loops).
- A target event with marker `X` and no matching source is deleted. Events without a marker are never touched.
- Duplicates with the same marker are removed.
- No separate state file: the calendar itself is the state.

## Preventing update loops

Servers rewrite notes (line endings, HTML) and drop URLs. `SyncEngine.matches` compares title, times, all-day, availability, location and whitespace-stripped notes, and ignores the URL, so a mirror is not "updated" on every run. The controller also ignores store-change notifications for 15 seconds after its own run.

## Privacy

`SyncEngine.makeDraft` for `p2c` copies only start, end and all-day. The title is the configured block title; location, URL and attendees are never set. Tests assert this.

## Why EventKit

The macOS Calendar app already syncs Google and Exchange. Using EventKit avoids OAuth apps, tenant consent and secrets. Trade-off: it works only while the Mac is on.
