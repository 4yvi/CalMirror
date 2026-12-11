import Foundation

public final class SyncEngine {
    private let store: EventStoring

    public init(store: EventStoring) {
        self.store = store
    }

    /// Runs one sync pass. Safe to call repeatedly: a second run without changes does nothing.
    public func run(personalID: String, corpID: String, settings: SyncSettings,
                    now: Date = Date(), dryRun: Bool = false,
                    allowMassDelete: Bool = false) throws -> SyncReport {
        guard !personalID.isEmpty, !corpID.isEmpty else { throw SyncError.notConfigured }
        guard personalID != corpID else { throw SyncError.sameCalendar }

        let (from, to) = window(now: now, settings: settings)
        let personal = try store.events(in: personalID, from: from, to: to)
        let corp = try store.events(in: corpID, from: from, to: to)

        var report = SyncReport()
        report.dryRun = dryRun

        // Plan both directions first, so the deletion limit applies to the whole run.
        var plans: [Plan] = []
        if settings.personalToCorp {
            plans.append(plan(.personalToCorp, source: personal, target: corp,
                              targetCalendarID: corpID, settings: settings))
        }
        if settings.corpToPersonal {
            plans.append(plan(.corpToPersonal, source: corp, target: personal,
                              targetCalendarID: personalID, settings: settings))
        }
        let deletions = plans.reduce(0) { $0 + $1.deletes.count }
        if deletions > settings.maxDeletesPerRun && !allowMassDelete {
            throw SyncError.tooManyDeletions(deletions)
        }

        for plan in plans {
            var r = DirectionReport()
            r.skipped = plan.skipped
            r.created = plan.creates.count
            r.updated = plan.updates.count
            r.deleted = plan.deletes.count
            if !dryRun {
                for draft in plan.creates { _ = try store.create(draft, in: plan.targetCalendarID) }
                for (id, draft) in plan.updates { try store.update(id: id, with: draft) }
                for id in plan.deletes { try store.delete(id: id) }
            }
            switch plan.direction {
            case .personalToCorp: report.personalToCorp = r
            case .corpToPersonal: report.corpToPersonal = r
            }
        }
        return report
    }

    /// Removes every event CalMirror created in both calendars (within the window).
    @discardableResult
    public func removeAllMirrors(personalID: String, corpID: String, settings: SyncSettings,
                                 now: Date = Date()) throws -> Int {
        let (from, to) = window(now: now, settings: settings)
        var count = 0
        for id in [personalID, corpID] where !id.isEmpty {
            for event in try store.events(in: id, from: from, to: to) where Marker.contains(event.notes) {
                try store.delete(id: event.id)
                count += 1
            }
        }
        return count
    }

    // MARK: - Planning

    private struct Plan {
        var direction: Direction
        var targetCalendarID: String
        var creates: [EventDraft] = []
        var updates: [(String, EventDraft)] = []
        var deletes: [String] = []
        var skipped = 0
    }

    private func window(now: Date, settings: SyncSettings) -> (Date, Date) {
        let calendar = Calendar.current
        let from = calendar.date(byAdding: .day, value: -settings.daysBack, to: now) ?? now
        let to = calendar.date(byAdding: .day, value: settings.daysForward, to: now) ?? now
        return (from, to)
    }

    private func plan(_ direction: Direction, source: [CalendarEvent], target: [CalendarEvent],
                      targetCalendarID: String, settings: SyncSettings) -> Plan {
        var plan = Plan(direction: direction, targetCalendarID: targetCalendarID)

        // What the target should contain, by source hash. Mirrors are never sources (no loops).
        var wanted: [String: EventDraft] = [:]
        for event in source where !Marker.contains(event.notes) {
            guard isEligible(event, direction: direction, settings: settings) else {
                plan.skipped += 1
                continue
            }
            let hash = fnv1a(event.key)
            wanted[hash] = makeDraft(event, direction: direction, hash: hash, settings: settings)
        }

        // What the target already contains, by marker.
        var existing: [String: [CalendarEvent]] = [:]
        for event in target {
            if let marker = Marker.parse(event.notes), marker.direction == direction {
                existing[marker.hash, default: []].append(event)
            }
        }

        for hash in wanted.keys.sorted() {
            guard let draft = wanted[hash] else { continue }
            if let mirrors = existing[hash], let first = mirrors.first {
                if !matches(first, draft, direction: direction) { plan.updates.append((first.id, draft)) }
                plan.deletes.append(contentsOf: mirrors.dropFirst().map { $0.id }) // duplicates
            } else {
                plan.creates.append(draft)
            }
        }
        for hash in existing.keys.sorted() where wanted[hash] == nil {
            plan.deletes.append(contentsOf: existing[hash]?.map { $0.id } ?? [])
        }
        return plan
    }

    func isEligible(_ event: CalendarEvent, direction: Direction, settings: SyncSettings) -> Bool {
        if event.isDeclined || event.isCancelled { return false }
        if settings.skipAllDay && event.isAllDay { return false }
        if settings.skipFree && !event.isBusy { return false }
        switch direction {
        case .personalToCorp:
            let title = event.title.lowercased()
            for keyword in settings.excludeKeywords where !keyword.isEmpty && title.contains(keyword.lowercased()) {
                return false
            }
        case .corpToPersonal:
            // Safety net if the server stripped our marker from a block we created.
            let notes = (event.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if event.title == settings.blockTitle && notes.isEmpty { return false }
        }
        return true
    }

    func makeDraft(_ event: CalendarEvent, direction: Direction, hash: String,
                   settings: SyncSettings) -> EventDraft {
        let marker = Marker.make(direction, hash: hash)
        switch direction {
        case .personalToCorp:
            // Nothing but time and the block title leaves the personal calendar.
            return EventDraft(title: settings.blockTitle, start: event.start, end: event.end,
                              isAllDay: event.isAllDay, location: nil, notes: marker, url: nil, isBusy: true)
        case .corpToPersonal:
            let body = (event.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let notes = body.isEmpty ? marker : body + "\n\n" + marker
            return EventDraft(title: event.title, start: event.start, end: event.end,
                              isAllDay: event.isAllDay, location: event.location, notes: notes,
                              url: event.url, isBusy: event.isBusy)
        }
    }

    /// Lenient comparison: servers rewrite notes (line endings, HTML) and drop URLs, so we compare
    /// notes without whitespace and ignore the URL. Prevents endless update loops.
    func matches(_ event: CalendarEvent, _ draft: EventDraft, direction: Direction) -> Bool {
        if event.title != draft.title { return false }
        if abs(event.start.timeIntervalSince(draft.start)) > 1 { return false }
        if abs(event.end.timeIntervalSince(draft.end)) > 1 { return false }
        if event.isAllDay != draft.isAllDay { return false }
        if event.isBusy != draft.isBusy { return false }
        if normalize(event.location) != normalize(draft.location) { return false }
        if direction == .corpToPersonal && normalize(event.notes) != normalize(draft.notes) { return false }
        return true
    }

    private func normalize(_ text: String?) -> String {
        return (text ?? "").components(separatedBy: .whitespacesAndNewlines).joined()
    }
}
