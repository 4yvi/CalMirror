import AppKit
import SwiftUI

@main
struct CalMirrorApp: App {
    @StateObject private var controller = SyncController()

    var body: some Scene {
        MenuBarExtra {
            MenuView(controller: controller)
        } label: {
            Image(systemName: controller.iconName)
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuView: View {
    @ObservedObject var controller: SyncController

    var body: some View {
        Text(controller.status)
        Divider()
        calendarPickers
        Divider()
        rules
        Divider()
        actions
        Divider()
        Button(tr("Quit", "Выход")) { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
    }

    @ViewBuilder private var calendarPickers: some View {
        Picker(tr("Personal calendar", "Личный календарь"), selection: $controller.personalID) {
            Text(tr("Not selected", "Не выбран")).tag("")
            ForEach(controller.calendars) { Text($0.label).tag($0.id) }
        }
        Picker(tr("Corporate calendar", "Корпоративный календарь"), selection: $controller.corpID) {
            Text(tr("Not selected", "Не выбран")).tag("")
            ForEach(controller.calendars) { Text($0.label).tag($0.id) }
        }
    }

    @ViewBuilder private var rules: some View {
        Toggle(tr("Personal → corporate (busy blocks)", "Личный → корп. (блоки «занято»)"), isOn: $controller.personalToCorp)
        Toggle(tr("Corporate → personal (full copy)", "Корп. → личный (полная копия)"), isOn: $controller.corpToPersonal)
        Toggle(tr("Skip all-day events", "Пропускать события на весь день"), isOn: $controller.skipAllDay)
        Toggle(tr("Skip events marked “free”", "Пропускать события «свободен»"), isOn: $controller.skipFree)
        Button(tr("Block title: ", "Название блока: ") + controller.blockTitle + "…") { controller.promptBlockTitle() }
        Button(tr("Never mirror words…", "Не переносить слова…")) { controller.promptExcludeKeywords() }
    }

    @ViewBuilder private var actions: some View {
        if !controller.hasAccess {
            Button(tr("Grant calendar access", "Дать доступ к календарям")) { controller.ensureAccess() }
        }
        if controller.needsMassDeleteConfirmation {
            Button(tr("Allow this deletion and sync", "Разрешить удаление и синхронизировать")) {
                controller.syncNow(force: true, allowMassDelete: true)
            }
        }
        Button(tr("Sync now", "Синхронизировать сейчас")) { controller.syncNow(force: true) }
        Button(tr("Dry run (change nothing)", "Пробный прогон (ничего не менять)")) { controller.syncNow(force: true, dryRun: true) }
        Toggle(tr("Pause", "Пауза"), isOn: $controller.paused)
        Toggle(tr("Launch at login", "Запускать при входе"), isOn: Binding(
            get: { controller.launchAtLogin },
            set: { controller.setLaunchAtLogin($0) }))
        Button(tr("Remove all CalMirror events…", "Удалить все события CalMirror…")) { controller.removeAllMirrors() }
    }
}
