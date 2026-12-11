import XCTest
@testable import SyncCore

final class SyncEngineTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var store: InMemoryStore!
    var engine: SyncEngine!
    var settings = SyncSettings()

    override func setUp() {
        store = InMemoryStore()
        engine = SyncEngine(store: store)
        settings = SyncSettings()
        settings.blockTitle = "Busy"
    }

    private func event(_ id: String, _ title: String, hoursFromNow: Double, hours: Double = 1,
                       notes: String? = nil, location: String? = nil) -> CalendarEvent {
        let start = now.addingTimeInterval(hoursFromNow * 3600)
        return CalendarEvent(id: id, key: id, title: title, start: start,
                             end: start.addingTimeInterval(hours * 3600), location: location, notes: notes)
    }

    private func sync(dryRun: Bool = false, allowMassDelete: Bool = false) throws -> SyncReport {
        return try engine.run(personalID: "personal", corpID: "corp", settings: settings,
                              now: now, dryRun: dryRun, allowMassDelete: allowMassDelete)
    }

    func testPersonalEventBecomesAnonymousBlockInCorp() throws {
        store.add(event("p1", "Dentist secret", hoursFromNow: 24, notes: "private notes", location: "Clinic"),
                  to: "personal")
        let report = try sync()
        XCTAssertEqual(report.personalToCorp.created, 1)
        let block = try XCTUnwrap(store.events["corp"]?.first)
        XCTAssertEqual(block.title, "Busy")
        XCTAssertNil(block.location)
        XCTAssertNil(block.url)
        XCTAssertFalse(block.notes?.contains("private") ?? false)
        XCTAssertFalse(block.notes?.contains("Dentist") ?? false)
        XCTAssertTrue(block.isBusy)
    }

    func testCorpEventIsCopiedFullyToPersonal() throws {
        store.add(event("c1", "Planning", hoursFromNow: 5, notes: "agenda", location: "Room 5"), to: "corp")
        let report = try sync()
        XCTAssertEqual(report.corpToPersonal.created, 1)
        let copy = try XCTUnwrap(store.events["personal"]?.first)
        XCTAssertEqual(copy.title, "Planning")
        XCTAssertEqual(copy.location, "Room 5")
        XCTAssertTrue(copy.notes?.hasPrefix("agenda") ?? false)
    }

    func testSecondRunIsIdempotentAndHasNoLoops() throws {
        store.add(event("p1", "A", hoursFromNow: 2), to: "personal")
        store.add(event("c1", "B", hoursFromNow: 4, notes: "x"), to: "corp")
        _ = try sync()
        let second = try sync()
        XCTAssertEqual(second.changes, 0)
        XCTAssertEqual(store.events["personal"]?.count, 2)
        XCTAssertEqual(store.events["corp"]?.count, 2)
        XCTAssertEqual(try sync().changes, 0)
    }

    func testSourceEditUpdatesMirror() throws {
        store.add(event("p1", "A", hoursFromNow: 2), to: "personal")
        _ = try sync()
        store.modify(id: "p1") { $0.start = $0.start.addingTimeInterval(3600); $0.end = $0.end.addingTimeInterval(3600) }
        // Same key, new time: mirror moves.
        let report = try sync()
        XCTAssertEqual(report.personalToCorp.updated, 1)
        let block = try XCTUnwrap(store.events["corp"]?.first)
        XCTAssertEqual(block.start, now.addingTimeInterval(3 * 3600))
    }

    func testSourceDeleteRemovesMirror() throws {
        store.add(event("p1", "A", hoursFromNow: 2), to: "personal")
        _ = try sync()
        store.remove(id: "p1")
        let report = try sync()
        XCTAssertEqual(report.personalToCorp.deleted, 1)
        XCTAssertEqual(store.events["corp"]?.count, 0)
    }

    func testManuallyDeletedMirrorIsRecreated() throws {
        store.add(event("p1", "A", hoursFromNow: 2), to: "personal")
        _ = try sync()
        store.remove(id: "mirror-1")
        XCTAssertEqual(try sync().personalToCorp.created, 1)
    }

    func testForeignEventsAreNeverDeleted() throws {
        store.add(event("c1", "Colleague meeting", hoursFromNow: 2), to: "corp")
        settings.corpToPersonal = false
        _ = try sync()
        XCTAssertEqual(store.events["corp"]?.map { $0.id }, ["c1"])
    }

    func testDeclinedAllDayFreeAndExcludedAreSkipped() throws {
        var declined = event("p1", "Declined", hoursFromNow: 1); declined.isDeclined = true
        var allDay = event("p2", "Holiday", hoursFromNow: 1); allDay.isAllDay = true
        var free = event("p3", "Free slot", hoursFromNow: 1); free.isBusy = false
        let excluded = event("p4", "Therapy session", hoursFromNow: 1)
        [declined, allDay, free, excluded].forEach { store.add($0, to: "personal") }
        settings.excludeKeywords = ["therapy"]
        let report = try sync()
        XCTAssertEqual(report.personalToCorp.created, 0)
        XCTAssertEqual(report.personalToCorp.skipped, 4)
    }

    func testDryRunChangesNothing() throws {
        store.add(event("p1", "A", hoursFromNow: 2), to: "personal")
        let report = try sync(dryRun: true)
        XCTAssertEqual(report.personalToCorp.created, 1)
        XCTAssertTrue(report.dryRun)
        XCTAssertEqual(store.events["corp"]?.count ?? 0, 0)
    }

    func testMassDeletionIsBlockedUnlessAllowed() throws {
        for i in 0..<30 { store.add(event("p\(i)", "E\(i)", hoursFromNow: Double(i + 1)), to: "personal") }
        _ = try sync()
        for i in 0..<30 { store.remove(id: "p\(i)") }
        XCTAssertThrowsError(try sync()) { XCTAssertEqual($0 as? SyncError, .tooManyDeletions(30)) }
        XCTAssertEqual(store.events["corp"]?.count, 30)
        XCTAssertEqual(try sync(allowMassDelete: true).personalToCorp.deleted, 30)
    }

    func testMisconfiguration() {
        XCTAssertThrowsError(try engine.run(personalID: "", corpID: "corp", settings: settings, now: now))
        XCTAssertThrowsError(try engine.run(personalID: "a", corpID: "a", settings: settings, now: now))
    }

    func testRemoveAllMirrorsKeepsRealEvents() throws {
        store.add(event("p1", "A", hoursFromNow: 2), to: "personal")
        store.add(event("c1", "B", hoursFromNow: 4), to: "corp")
        _ = try sync()
        XCTAssertEqual(try engine.removeAllMirrors(personalID: "personal", corpID: "corp",
                                                   settings: settings, now: now), 2)
        XCTAssertEqual(store.events["personal"]?.map { $0.id }, ["p1"])
        XCTAssertEqual(store.events["corp"]?.map { $0.id }, ["c1"])
    }
}
