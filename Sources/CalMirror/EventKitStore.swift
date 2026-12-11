import EventKit
import Foundation
import SyncCore

struct CalendarInfo: Identifiable, Equatable {
    let id: String
    let title: String
    let source: String
    var label: String { source.isEmpty ? title : "\(title) (\(source))" }
}

enum StoreError: Error { case notFound, noCalendar }

/// EventKit adapter. The system Calendar app already syncs Google and Exchange,
/// so no OAuth and no server credentials are needed.
final class EventKitStore: EventStoring {
    let store = EKEventStore()

    // MARK: Access

    var hasAccess: Bool {
        // 3 == .fullAccess (macOS 14+) or .authorized (macOS 13).
        return EKEventStore.authorizationStatus(for: .event).rawValue == 3
    }

    func requestAccess(_ completion: @escaping (Bool) -> Void) {
        let handler: (Bool, Error?) -> Void = { granted, _ in
            DispatchQueue.main.async { completion(granted) }
        }
        #if compiler(>=5.9)
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents(completion: handler)
            return
        }
        #endif
        store.requestAccess(to: .event, completion: handler)
    }

    // MARK: Calendars

    func writableCalendars() -> [CalendarInfo] {
        return store.calendars(for: .event)
            .filter { $0.allowsContentModifications }
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, source: $0.source?.title ?? "") }
            .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    private func calendar(_ id: String) throws -> EKCalendar {
        guard let calendar = store.calendar(withIdentifier: id) else { throw StoreError.noCalendar }
        return calendar
    }

    // MARK: EventStoring

    func events(in calendarID: String, from: Date, to: Date) throws -> [CalendarEvent] {
        let calendar = try self.calendar(calendarID)
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: [calendar])
        return store.events(matching: predicate).map { event in
            let identifier = event.eventIdentifier ?? event.calendarItemIdentifier
            let me = event.attendees?.first { $0.isCurrentUser }
            return CalendarEvent(
                id: identifier,
                key: "\(identifier)@\(Int(event.startDate.timeIntervalSince1970))",
                title: event.title ?? "",
                start: event.startDate,
                end: event.endDate,
                isAllDay: event.isAllDay,
                location: event.location,
                notes: event.notes,
                url: event.url,
                isBusy: event.availability != .free,
                isDeclined: me?.participantStatus == .declined,
                isCancelled: event.status == .canceled)
        }
    }

    func create(_ draft: EventDraft, in calendarID: String) throws -> String {
        let event = EKEvent(eventStore: store)
        event.calendar = try calendar(calendarID)
        apply(draft, to: event)
        try store.save(event, span: .thisEvent, commit: true)
        return event.eventIdentifier ?? event.calendarItemIdentifier
    }

    func update(id: String, with draft: EventDraft) throws {
        guard let event = store.event(withIdentifier: id) else { throw StoreError.notFound }
        apply(draft, to: event)
        try store.save(event, span: .thisEvent, commit: true)
    }

    func delete(id: String) throws {
        guard let event = store.event(withIdentifier: id) else { return }
        try store.remove(event, span: .thisEvent, commit: true)
    }

    private func apply(_ draft: EventDraft, to event: EKEvent) {
        event.title = draft.title
        event.startDate = draft.start
        event.endDate = draft.end
        event.isAllDay = draft.isAllDay
        event.location = draft.location
        event.notes = draft.notes
        event.url = draft.url
        event.availability = draft.isBusy ? .busy : .free
    }
}
