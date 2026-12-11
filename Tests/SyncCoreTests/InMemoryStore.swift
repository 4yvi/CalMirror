import Foundation
@testable import SyncCore

/// Minimal calendar database for tests.
final class InMemoryStore: EventStoring {
    private(set) var events: [String: [CalendarEvent]] = [:]   // calendarID -> events
    private var counter = 0

    @discardableResult
    func add(_ event: CalendarEvent, to calendarID: String) -> String {
        events[calendarID, default: []].append(event)
        return event.id
    }

    func events(in calendarID: String, from: Date, to: Date) throws -> [CalendarEvent] {
        return (events[calendarID] ?? []).filter { $0.end > from && $0.start < to }
    }

    func create(_ draft: EventDraft, in calendarID: String) throws -> String {
        counter += 1
        let id = "mirror-\(counter)"
        events[calendarID, default: []].append(CalendarEvent(
            id: id, key: id, title: draft.title, start: draft.start, end: draft.end,
            isAllDay: draft.isAllDay, location: draft.location, notes: draft.notes,
            url: draft.url, isBusy: draft.isBusy))
        return id
    }

    func update(id: String, with draft: EventDraft) throws {
        for (calendar, list) in events {
            guard let index = list.firstIndex(where: { $0.id == id }) else { continue }
            events[calendar]?[index].title = draft.title
            events[calendar]?[index].start = draft.start
            events[calendar]?[index].end = draft.end
            events[calendar]?[index].isAllDay = draft.isAllDay
            events[calendar]?[index].location = draft.location
            events[calendar]?[index].notes = draft.notes
            events[calendar]?[index].isBusy = draft.isBusy
        }
    }

    func delete(id: String) throws {
        for calendar in events.keys { events[calendar]?.removeAll { $0.id == id } }
    }

    func remove(id: String) { try? delete(id: id) }

    func modify(id: String, _ change: (inout CalendarEvent) -> Void) {
        for (calendar, list) in events {
            if let index = list.firstIndex(where: { $0.id == id }) { change(&events[calendar]![index]) }
        }
    }
}
