import AppKit
import EventKit
import Foundation
import ServiceManagement
import SyncCore

/// Owns settings, runs the sync engine in the background, drives the menu.
final class SyncController: ObservableObject {
    private let store = EventKitStore()
    private let queue = DispatchQueue(label: "calmirror.sync")
    private let defaults = UserDefaults.standard
    private var running = false
    private var lastFinish = Date.distantPast
    private var timer: Timer?
    private var pendingWork: DispatchWorkItem?

    @Published var calendars: [CalendarInfo] = []
    @Published var status = ""
    @Published var needsMassDeleteConfirmation = false
    @Published var hasAccess = false
    @Published var launchAtLogin = false

    @Published var personalID: String { didSet { save(); scheduleSync() } }
    @Published var corpID: String { didSet { save(); scheduleSync() } }
    @Published var personalToCorp: Bool { didSet { save(); scheduleSync() } }
    @Published var corpToPersonal: Bool { didSet { save(); scheduleSync() } }
    @Published var skipAllDay: Bool { didSet { save(); scheduleSync() } }
    @Published var skipFree: Bool { didSet { save(); scheduleSync() } }
    @Published var paused: Bool { didSet { save() } }
    @Published var blockTitle: String { didSet { save(); scheduleSync() } }
    @Published var excludeKeywords: String { didSet { save(); scheduleSync() } }

    init() {
        let d = UserDefaults.standard
        personalID = d.string(forKey: "personalID") ?? ""
        corpID = d.string(forKey: "corpID") ?? ""
        personalToCorp = d.object(forKey: "personalToCorp") as? Bool ?? true
        corpToPersonal = d.object(forKey: "corpToPersonal") as? Bool ?? true
        skipAllDay = d.object(forKey: "skipAllDay") as? Bool ?? true
        skipFree = d.object(forKey: "skipFree") as? Bool ?? true
        paused = d.bool(forKey: "paused")
        blockTitle = d.string(forKey: "blockTitle") ?? tr("Busy", "Занято")
        excludeKeywords = d.string(forKey: "excludeKeywords") ?? ""
        status = tr("Starting…", "Запуск…")
        launchAtLogin = SMAppService.mainApp.status == .enabled

        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            self?.storeChanged()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            self?.syncNow()
        }
        ensureAccess()
    }

    // MARK: Settings

    private func save() {
        defaults.set(personalID, forKey: "personalID")
        defaults.set(corpID, forKey: "corpID")
        defaults.set(personalToCorp, forKey: "personalToCorp")
        defaults.set(corpToPersonal, forKey: "corpToPersonal")
        defaults.set(skipAllDay, forKey: "skipAllDay")
        defaults.set(skipFree, forKey: "skipFree")
        defaults.set(paused, forKey: "paused")
        defaults.set(blockTitle, forKey: "blockTitle")
        defaults.set(excludeKeywords, forKey: "excludeKeywords")
    }

    private var settings: SyncSettings {
        var s = SyncSettings()
        s.personalToCorp = personalToCorp
        s.corpToPersonal = corpToPersonal
        s.skipAllDay = skipAllDay
        s.skipFree = skipFree
        s.blockTitle = blockTitle.isEmpty ? tr("Busy", "Занято") : blockTitle
        s.excludeKeywords = excludeKeywords.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return s
    }

    var iconName: String {
        if paused { return "pause.circle" }
        if !hasAccess || personalID.isEmpty || corpID.isEmpty { return "exclamationmark.circle" }
        return running ? "arrow.triangle.2.circlepath.circle" : "arrow.triangle.2.circlepath"
    }

    // MARK: Access and calendars

    func ensureAccess() {
        hasAccess = store.hasAccess
        if hasAccess {
            refreshCalendars()
            syncNow()
        } else {
            status = tr("Calendar access needed", "Нужен доступ к календарям")
            store.requestAccess { [weak self] granted in
                guard let self = self else { return }
                self.hasAccess = granted
                if granted {
                    self.refreshCalendars()
                    self.syncNow()
                } else {
                    self.status = tr("Access denied. Allow it in System Settings → Privacy → Calendars.",
                                     "Доступ запрещён. Разрешите в Системных настройках → Конфиденциальность → Календари.")
                }
            }
        }
    }

    func refreshCalendars() {
        calendars = store.writableCalendars()
    }

    // MARK: Triggers

    private func storeChanged() {
        refreshCalendars()
        // Our own writes also fire this notification; ignore the echo for a few seconds.
        if Date().timeIntervalSince(lastFinish) < 15 { return }
        scheduleSync()
    }

    /// Debounced sync after settings or calendar changes.
    private func scheduleSync() {
        pendingWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.syncNow() }
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    // MARK: Sync

    func syncNow(force: Bool = false, dryRun: Bool = false, allowMassDelete: Bool = false) {
        guard hasAccess, !running else { return }
        if paused && !force { return }
        guard !personalID.isEmpty, !corpID.isEmpty else {
            status = tr("Choose personal and corporate calendars", "Выберите личный и корпоративный календари")
            return
        }
        running = true
        needsMassDeleteConfirmation = false
        status = tr("Syncing…", "Синхронизация…")
        let (personal, corp, settings) = (personalID, corpID, self.settings)
        queue.async { [weak self] in
            guard let self = self else { return }
            let result = Result {
                try SyncEngine(store: self.store).run(personalID: personal, corpID: corp, settings: settings,
                                                      dryRun: dryRun, allowMassDelete: allowMassDelete)
            }
            DispatchQueue.main.async { self.finish(result) }
        }
    }

    private func finish(_ result: Result<SyncReport, Error>) {
        running = false
        lastFinish = Date()
        let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short)
        switch result {
        case .success(let report):
            let p = report.personalToCorp, c = report.corpToPersonal
            let summary = tr(
                "→ work: +\(p.created) ~\(p.updated) −\(p.deleted)   ← personal: +\(c.created) ~\(c.updated) −\(c.deleted)",
                "→ корп: +\(p.created) ~\(p.updated) −\(p.deleted)   ← личный: +\(c.created) ~\(c.updated) −\(c.deleted)")
            status = report.dryRun
                ? tr("Dry run \(time): ", "Пробный прогон \(time): ") + summary
                : tr("Synced \(time): ", "Синхронизировано \(time): ") + summary
        case .failure(let error):
            if case SyncError.tooManyDeletions(let count) = error {
                needsMassDeleteConfirmation = true
                status = tr("Paused: sync would delete \(count) events", "Остановлено: синхронизация удалила бы событий: \(count)")
            } else if case SyncError.sameCalendar = error {
                status = tr("Personal and corporate calendars must differ", "Личный и корпоративный календари должны отличаться")
            } else {
                status = tr("Error: \(error.localizedDescription)", "Ошибка: \(error.localizedDescription)")
            }
        }
    }

    func removeAllMirrors() {
        let alert = NSAlert()
        alert.messageText = tr("Remove all events created by CalMirror?", "Удалить все события, созданные CalMirror?")
        alert.informativeText = tr("Your own events are not touched. Sync will be paused.",
                                   "Ваши собственные события не затрагиваются. Синхронизация будет приостановлена.")
        alert.addButton(withTitle: tr("Remove", "Удалить"))
        alert.addButton(withTitle: tr("Cancel", "Отмена"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        paused = true
        let (personal, corp, settings) = (personalID, corpID, self.settings)
        queue.async { [weak self] in
            guard let self = self else { return }
            let result = Result { try SyncEngine(store: self.store).removeAllMirrors(personalID: personal, corpID: corp, settings: settings) }
            DispatchQueue.main.async {
                switch result {
                case .success(let count): self.status = tr("Removed \(count) events. Sync is paused.", "Удалено событий: \(count). Синхронизация на паузе.")
                case .failure(let error): self.status = tr("Error: \(error.localizedDescription)", "Ошибка: \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: Prompts

    func promptBlockTitle() {
        if let value = promptText(title: tr("Block title in the corporate calendar", "Название блока в корпоративном календаре"),
                                  message: tr("Personal events appear there under this title, with no details.",
                                              "Личные события будут там под этим названием, без деталей."),
                                  current: blockTitle) {
            blockTitle = value
        }
    }

    func promptExcludeKeywords() {
        if let value = promptText(title: tr("Never mirror personal events containing", "Не переносить личные события со словами"),
                                  message: tr("Comma-separated words, matched in the event title.",
                                              "Слова через запятую, ищутся в названии события."),
                                  current: excludeKeywords) {
            excludeKeywords = value
        }
    }

    private func promptText(title: String, message: String, current: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = current
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: tr("Cancel", "Отмена"))
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    // MARK: Login item

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            status = tr("Launch at login failed: \(error.localizedDescription)", "Автозапуск не настроен: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
