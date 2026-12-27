// The menu bar item, the keyboard shortcuts and opening at login.

import AppKit
import Carbon

let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var store: Store!
    private var controller: Controller!
    private var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let env = ProcessInfo.processInfo.environment
        let demo = env["TUCK_DEMO"] == "1"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "local.tuck")
            .filter { $0 != NSRunningApplication.current }
        if !others.isEmpty, !demo {
            NSApp.terminate(nil)  // already running
            return
        }

        store = Store(dir: Store.defaultDir())
        let firstRun = store.isNew
        if demo {
            if store.isNew { Samples.seed(store, pinFirst: true) }
            store.updateSettings { $0.hideFromScreenSharing = false }
        } else if firstRun {
            Samples.welcome(store)
        }
        store.saveNow()
        applyAppearance()

        controller = Controller(store: store)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Icons.statusImage()
        statusItem.button?.toolTip = "Tuck"
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        HotKeys.register(1, key: kVK_ANSI_N) { [weak self] in self?.controller.newNote() }
        HotKeys.register(2, key: kVK_ANSI_T) { [weak self] in self?.controller.toggleLast() }
        HotKeys.register(3, key: kVK_ANSI_L) { [weak self] in self?.controller.showTasks() }
        HotKeys.register(4, key: kVK_ANSI_H) { [weak self] in self?.controller.toggleTabs() }

        controller.start()
        if demo {
            controller.showDemo(0)
        } else if firstRun, let welcome = store.notes.first {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.controller.show(.note(welcome.id), focus: false)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { store?.saveNow() }

    private func applyAppearance() {
        switch store.settings.appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let c = controller else { return }
        let s = store.settings
        menu.addItem(ActionItem("New Note", key: "n", mods: [.control, .option]) { c.newNote() })
        menu.addItem(ActionItem("New To-do List") { c.newNote(kind: .todo) })
        menu.addItem(ActionItem("All Tasks", key: "l", mods: [.control, .option]) { c.show(.tasks, focus: true) })

        let notes = store.notes
        if !notes.isEmpty {
            menu.addItem(.separator())
            for n in notes.prefix(40) {
                menu.addItem(ActionItem(n.displayTitle, image: Icons.dot(Theme.note(n.color))) { c.show(.note(n.id), focus: true) })
            }
        }
        let archived = store.archived
        if !archived.isEmpty {
            menu.addItem(submenu("Archive", archived.map { n in
                ActionItem(n.displayTitle, image: Icons.dot(Theme.note(n.color))) { c.restore(n.id) }
            }))
        }

        menu.addItem(.separator())
        menu.addItem(submenu("Tabs on the Edge", Edge.allCases.map { e in
            ActionItem(e.title, on: s.edge == e) { c.setEdge(e) }
        }))
        menu.addItem(submenu("Appearance", AppearanceChoice.allCases.map { a in
            ActionItem(a.title, on: s.appearance == a) { [weak self] in
                self?.store.updateSettings { $0.appearance = a }
                self?.applyAppearance()
                c.appearanceChanged()
            }
        }))
        menu.addItem(ActionItem(s.tabsHidden ? "Show Tabs" : "Hide Tabs", key: "h", mods: [.control, .option]) { c.toggleTabs() })
        menu.addItem(ActionItem("Hide from Screen Sharing", on: s.hideFromScreenSharing) { c.setSharing(!s.hideFromScreenSharing) })
        menu.addItem(ActionItem("Open at Login", on: LoginItem.isOn) { LoginItem.set(!LoginItem.isOn) })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Show Notes File") {
            NSWorkspace.shared.activateFileViewerSelecting([Store.defaultDir().appendingPathComponent("notes.json")])
        })
        menu.addItem(ActionItem("About Tuck \(appVersion)") {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.orderFrontStandardAboutPanel(nil)
        })
        menu.addItem(ActionItem("Quit Tuck", key: "q") { NSApp.terminate(nil) })
    }
}

/// Shortcuts that work in every app: Control-Option plus a letter.
/// Carbon hot keys need no Accessibility permission.
enum HotKeys {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var refs: [EventHotKeyRef?] = []
    private static var installed = false

    static func register(_ id: UInt32, key: Int, _ action: @escaping () -> Void) {
        if !installed {
            installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
                var hotKey = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
                let id = hotKey.id
                DispatchQueue.main.async { HotKeys.actions[id]?() }
                return noErr
            }, 1, &spec, nil, nil)
        }
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x5475_636B), id: id)  // "Tuck"
        RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), hotKeyID, GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
        actions[id] = action
    }
}

/// Opening at login, with a LaunchAgent like the installer writes.
enum LoginItem {
    static let label = "local.tuck"

    static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isOn: Bool { FileManager.default.fileExists(atPath: url.path) }

    static func set(_ on: Bool) {
        guard on else { try? FileManager.default.removeItem(at: url); return }
        guard let exe = Bundle.main.executablePath else { return }
        let plist: [String: Any] = ["Label": label, "ProgramArguments": [exe], "RunAtLoad": true,
                                    "ProcessType": "Interactive"]
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

enum Samples {
    static func welcome(_ store: Store) {
        store.add(title: "Welcome to Tuck", body: """
            Your notes live along the edge of the screen. Move the pointer to the right edge to see them, and rest on a tab to open it.

            \(Checklist.open) Rest on a tab to peek at a note
            \(Checklist.open) Type [] and a space to start a task
            \(Checklist.open) Add a time like @18:00 to get a reminder glow
            \(Checklist.open) Pick another edge from the menu bar icon

            Everything saves as you type.
            """, color: 3)
    }

    static func notes(now: Date = Date()) -> [Note] {
        let cal = Calendar.current
        let soon = cal.date(byAdding: .minute, value: -5, to: now) ?? now
        let later = cal.date(byAdding: .hour, value: 3, to: now) ?? now
        func stamp(_ d: Date) -> String {
            let c = cal.dateComponents([.day, .month, .hour, .minute], from: d)
            return String(format: "@%d/%d %d:%02d", c.day ?? 1, c.month ?? 1, c.hour ?? 9, c.minute ?? 0)
        }
        let o = Checklist.open, d = Checklist.done
        return [
            Note(title: "Today", body: """
                \(d) Morning stand-up
                \(o) Review the pull request \(stamp(soon))
                \(o) Book the dentist \(stamp(later))
                \(o) Water the plants

                Ask about the launch date before Friday.
                """, color: 0, kind: .todo),
            Note(title: "Ideas", body: """
                A tiny timer that lives in the menu bar
                Dark mode for the wallpaper app
                Short how-to posts, one a week
                """, color: 1),
            Note(title: "Groceries", body: "\(o) Oat milk\n\(o) Lemons\n\(d) Coffee beans\n\(o) Bread\n\(o) Tomatoes", color: 2, kind: .todo),
            Note(title: "Reading", body: "Notes on Swift concurrency\nhttps://www.swift.org/documentation/\n\n\(o) Finish chapter 4", color: 3),
            Note(title: "Trip", body: "\(o) Passports\n\(o) Chargers\n\(o) Book the airport taxi", color: 4, kind: .todo),
        ]
    }

    static func seed(_ store: Store, pinFirst: Bool) {
        for (i, n) in notes().enumerated() {
            let added = store.add(title: n.title, body: n.body, color: n.color, kind: n.kind)
            if pinFirst && i == 0 { store.update(added.id) { $0.pinned = true } }
        }
    }
}
