import Foundation

/// Direction of a mirror. `p2c` = personal calendar -> corporate calendar (details hidden),
/// `c2p` = corporate calendar -> personal calendar (full copy).
public enum Direction: String, Codable {
    case personalToCorp = "p2c"
    case corpToPersonal = "c2p"
}

/// An event as read from a calendar store.
public struct CalendarEvent: Equatable {
    public var id: String
    /// Stable key of one occurrence (recurring events are handled per occurrence).
    public var key: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var location: String?
    public var notes: String?
    public var url: URL?
    public var isBusy: Bool
    public var isDeclined: Bool
    public var isCancelled: Bool

    public init(id: String, key: String, title: String, start: Date, end: Date,
                isAllDay: Bool = false, location: String? = nil, notes: String? = nil,
                url: URL? = nil, isBusy: Bool = true, isDeclined: Bool = false,
                isCancelled: Bool = false) {
        self.id = id
        self.key = key
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.notes = notes
        self.url = url
        self.isBusy = isBusy
        self.isDeclined = isDeclined
        self.isCancelled = isCancelled
    }
}

/// Content of an event to create or update.
public struct EventDraft: Equatable {
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var location: String?
    public var notes: String?
    public var url: URL?
    public var isBusy: Bool

    public init(title: String, start: Date, end: Date, isAllDay: Bool,
                location: String? = nil, notes: String? = nil, url: URL? = nil, isBusy: Bool = true) {
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.location = location
        self.notes = notes
        self.url = url
        self.isBusy = isBusy
    }
}

/// Abstraction over the calendar database (EventKit in the app, in-memory in tests).
public protocol EventStoring {
    func events(in calendarID: String, from: Date, to: Date) throws -> [CalendarEvent]
    func create(_ draft: EventDraft, in calendarID: String) throws -> String
    func update(id: String, with draft: EventDraft) throws
    func delete(id: String) throws
}

public struct SyncSettings: Equatable {
    public var personalToCorp = true
    public var corpToPersonal = true
    public var skipAllDay = true
    public var skipFree = true
    /// Title of the block created in the corporate calendar.
    public var blockTitle = "Busy"
    /// Personal events whose title contains one of these words are never mirrored.
    public var excludeKeywords: [String] = []
    public var daysBack = 7
    public var daysForward = 31
    /// Safety net: abort if one run would delete more events than this.
    public var maxDeletesPerRun = 25

    public init() {}
}

public struct DirectionReport: Equatable {
    public var created = 0
    public var updated = 0
    public var deleted = 0
    public var skipped = 0
    public init() {}
    public var changes: Int { created + updated + deleted }
}

public struct SyncReport: Equatable {
    public var personalToCorp = DirectionReport()
    public var corpToPersonal = DirectionReport()
    public var dryRun = false
    public init() {}
    public var changes: Int { personalToCorp.changes + corpToPersonal.changes }
}

public enum SyncError: Error, Equatable {
    case notConfigured
    case sameCalendar
    case tooManyDeletions(Int)
}
