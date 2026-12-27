// Runs the handle and the panel: hover, open, switch pages, tuck away.

import AppKit
import QuartzCore

/// Panels that float over every app without making Tuck the active app.
final class StripPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class NotePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

enum Target: Equatable {
    case tasks
    case note(UUID)

    var tab: TabKind {
        switch self {
        case .tasks: return .tasks
        case .note(let id): return .note(id)
        }
    }
}

final class Controller: NSObject {
    let store: Store
    let handle: StripPanel
    let handleView = HandleView(frame: .zero)
    let panel: NotePanel
    let shell = ShellView(frame: CGRect(origin: .zero, size: DockGeometry.panelSize))
    let noteView: NoteView
    let tasksView: TasksView

    /// What the panel shows while it's open.
    private(set) var open: Target?
    private var lastOpened: Target?
    private var peeking = false
    private var hoverSince: Date?
    private var lastInside = Date()
    private var lastTyped = Date.distantPast
    private var menuDepth = 0
    private var timer: Timer?
    private var ticks = 0
    private var clickMonitor: Any?
    /// Keeps the panel open for the demo screenshot.
    var holdOpen = false

    init(store: Store) {
        self.store = store
        let pageSize = CGSize(width: DockGeometry.panelSize.width, height: DockGeometry.panelSize.height - DockGeometry.pageTop)
        noteView = NoteView(frame: CGRect(origin: .zero, size: pageSize))
        tasksView = TasksView(frame: CGRect(origin: .zero, size: pageSize))
        let style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        handle = StripPanel(contentRect: .zero, styleMask: style, backing: .buffered, defer: false)
        panel = NotePanel(contentRect: CGRect(origin: .zero, size: DockGeometry.panelSize), styleMask: style, backing: .buffered, defer: false)
        super.init()
        let dark = NSAppearance(named: .darkAqua)
        for p in [handle as NSPanel, panel as NSPanel] {
            p.isFloatingPanel = true
            p.level = .floating
            p.backgroundColor = .clear
            p.isOpaque = false
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            p.hidesOnDeactivate = false
            p.isMovable = false
            p.isReleasedWhenClosed = false
            p.animationBehavior = .none
            p.appearance = dark
        }
        handle.hasShadow = true
        handle.contentView = handleView
        panel.hasShadow = true
        panel.contentView = shell
        shell.autoresizingMask = [.width, .height]

        handleView.onClick = { [weak self] in self?.handleClicked() }
        handleView.onRightClick = { [weak self] e in self?.handleMenu(e) }
        shell.chips.onSelect = { [weak self] kind in self?.chipSelected(kind) }
        shell.chips.onRightClick = { [weak self] kind, e in self?.chipMenu(kind, e) }
        wireViews()

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        nc.addObserver(self, selector: #selector(menuBegan), name: NSMenu.didBeginTrackingNotification, object: nil)
        nc.addObserver(self, selector: #selector(menuEnded), name: NSMenu.didEndTrackingNotification, object: nil)
    }

    func start() {
        relayout()
        let t = Timer(timeInterval: 0.1, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = 0.03
        RunLoop.main.add(t, forMode: .common)
        timer = t
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.open != nil, !self.isPinned, !self.holdOpen else { return }
            self.close()
        }
        if let pinned = store.notes.first(where: { $0.pinned }) { show(.note(pinned.id), focus: false) }
    }

    private func wireViews() {
        noteView.onTitle = { [weak self] t in self?.editOpen { $0.title = t } }
        noteView.onBody = { [weak self] b in self?.editOpen { $0.body = b } }
        noteView.onColor = { [weak self] c in self?.editOpen { $0.color = c }; self?.noteView.color = c }
        noteView.onKind = { [weak self] k in self?.editOpen { $0.kind = k }; self?.noteView.kind = k }
        noteView.onPin = { [weak self] on in self?.editOpen { $0.pinned = on }; self?.noteView.pinned = on }
        noteView.onArchive = { [weak self] in self?.archiveOpen() }
        noteView.onEscape = { [weak self] in self?.close() }
        tasksView.onToggle = { [weak self] ref in self?.toggle(ref) }
        tasksView.onOpenNote = { [weak self] id in self?.show(.note(id), focus: true) }
        tasksView.onEscape = { [weak self] in self?.close() }
    }

    // MARK: State

    var screen: NSScreen? { NSScreen.screens.first }
    var geometry: DockGeometry { DockGeometry(edge: store.settings.edge, area: screen?.visibleFrame ?? .zero) }

    var items: [TabItem] {
        let now = Date()
        let tasks = store.allTasks()
        let openCount = tasks.filter { !$0.task.done }.count
        let anyDue = tasks.contains { !$0.task.done && ($0.task.due.map { $0 <= now } ?? false) }
        var out = [TabItem(kind: .tasks, title: "All tasks", color: Theme.tasksColor,
                           badge: openCount > 0 ? "\(openCount)" : nil, glowing: anyDue)]
        for n in store.notes {
            out.append(TabItem(kind: .note(n.id), title: n.displayTitle, color: n.color,
                               glowing: Checklist.isDue(n.body, now: now)))
        }
        out.append(TabItem(kind: .add, title: "New note", color: Theme.tasksColor))
        return out
    }

    private func exists(_ t: Target) -> Bool {
        switch t {
        case .tasks: return true
        case .note(let id): return store.notes.contains { $0.id == id }
        }
    }

    private var isPinned: Bool {
        if case .note(let id)? = open { return store.note(id)?.pinned == true }
        return false
    }

    func relayout() {
        let g = geometry
        handleView.edge = g.edge
        refreshTabs()
        handle.setFrame(g.handleFrame(peek: peeking), display: true)
        if store.settings.tabsHidden { handle.orderOut(nil) } else { handle.orderFrontRegardless() }
        if open != nil { panel.setFrame(g.panelFrame(), display: true) }
        applySharing()
    }

    private func refreshTabs() {
        let now = Date()
        handleView.dots = store.notes.map { ($0.color, Checklist.isDue($0.body, now: now)) }
        shell.chips.load(items, selected: open?.tab ?? lastOpened?.tab)
    }

    func applySharing() {
        let type: NSWindow.SharingType = store.settings.hideFromScreenSharing ? .none : .readOnly
        handle.sharingType = type
        panel.sharingType = type
    }

    // MARK: Hover

    @objc private func tick() {
        ticks += 1
        let now = Date()
        if ticks % 20 == 0 {
            handleView.dots = store.notes.map { ($0.color, Checklist.isDue($0.body, now: now)) }
            if case .note(_)? = open { noteView.textView.restyle() }
        }
        handleView.pulse = 0.5 + 0.5 * CGFloat(sin(now.timeIntervalSinceReferenceDate * 3))
        guard !store.settings.tabsHidden || open != nil else { return }

        let p = NSEvent.mouseLocation
        let g = geometry
        let onHandle = !store.settings.tabsHidden && g.hitFrame(screen: screen?.frame).contains(p)
        let inPanel = panel.isVisible && panel.frame.insetBy(dx: -16, dy: -16).contains(p)

        if onHandle != peeking, menuDepth == 0 {
            peeking = onHandle
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.18
                c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
                self.handle.animator().setFrame(g.handleFrame(peek: onHandle), display: true)
            }
        }
        if onHandle, open == nil {
            if let since = hoverSince {
                if now.timeIntervalSince(since) > 0.15 { hoverSince = nil; show(defaultTarget, focus: false) }
            } else {
                hoverSince = now
            }
        } else if !onHandle {
            hoverSince = nil
        }
        if onHandle || inPanel { lastInside = now }
        if open != nil, !isPinned, !holdOpen, menuDepth == 0,
           now.timeIntervalSince(lastInside) > 0.8, now.timeIntervalSince(lastTyped) > 1.5 {
            close()
        }
    }

    private var defaultTarget: Target {
        if let t = lastOpened, exists(t) { return t }
        if let first = store.notes.first { return .note(first.id) }
        return .tasks
    }

    private func handleClicked() {
        if open != nil, panel.isKeyWindow { close() } else { show(open ?? defaultTarget, focus: true) }
    }

    private func chipSelected(_ kind: TabKind) {
        switch kind {
        case .tasks: show(.tasks, focus: true)
        case .note(let id): show(.note(id), focus: true)
        case .add: newNote()
        }
    }

    @objc private func menuBegan(_ n: Notification) { menuDepth += 1 }
    @objc private func menuEnded(_ n: Notification) {
        menuDepth = max(0, menuDepth - 1)
        lastInside = Date()
    }

    @objc private func screensChanged(_ n: Notification) { relayout() }

    // MARK: Open, switch, close

    private func load(_ t: Target) {
        switch t {
        case .note(let id):
            guard let note = store.note(id) else { return }
            noteView.load(note, edge: store.settings.edge)
            shell.page = noteView
        case .tasks:
            tasksView.load(store.allTasks(), notes: store.notes, edge: store.settings.edge)
            shell.page = tasksView
        }
    }

    func show(_ t: Target, focus: Bool, animated: Bool = true) {
        guard exists(t) else { return }
        let wasOpen = open != nil && panel.isVisible
        if t != open || !wasOpen { load(t) }
        open = t
        lastOpened = t
        lastInside = Date()
        refreshTabs()
        applySharing()
        let g = geometry
        if !wasOpen {
            // Grow out of the handle, then fade the contents in.
            let end = g.panelFrame()
            if animated {
                panel.setFrame(g.handleFrame(peek: true), display: true)
                shell.container.alphaValue = 0
                panel.alphaValue = 1
                panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup({ c in
                    c.duration = 0.34
                    c.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
                    self.panel.animator().setFrame(end, display: true)
                }, completionHandler: { [weak self] in self?.panel.invalidateShadow() })
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                    guard let self, self.open != nil else { return }
                    NSAnimationContext.runAnimationGroup { c in
                        c.duration = 0.22
                        self.shell.container.animator().alphaValue = 1
                    }
                }
            } else {
                panel.setFrame(end, display: true)
                shell.container.alphaValue = 1
                panel.alphaValue = 1
                panel.orderFrontRegardless()
            }
        }
        if !focus, !wasOpen {
            panel.makeFirstResponder(nil)   // don't leave the title selected
        }
        if focus {
            panel.makeKeyAndOrderFront(nil)
            switch t {
            case .note(_): noteView.focusBody()
            case .tasks: panel.makeFirstResponder(tasksView)
            }
        }
    }

    func close() {
        guard let t = open else { return }
        open = nil
        if case .note(let id) = t {
            // A bare "@15:00" gets its date once the note is put away.
            store.update(id) { $0.body = Checklist.expandTimes($0.body) }
        }
        store.saveNow()
        let end = geometry.handleFrame(peek: peeking)
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.1
            self.shell.container.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.open == nil else { return }
            NSAnimationContext.runAnimationGroup({ c in
                c.duration = 0.26
                c.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
                self.panel.animator().setFrame(end, display: true)
            }, completionHandler: { [weak self] in
                guard let self, self.open == nil else { return }
                self.panel.orderOut(nil)
            })
        })
        refreshTabs()
    }

    func toggleLast() {
        if open != nil { return close() }
        show(defaultTarget, focus: true)
    }

    func showTasks() {
        if open == .tasks { close() } else { show(.tasks, focus: true) }
    }

    // MARK: Changes

    private func editOpen(_ change: (inout Note) -> Void) {
        guard case .note(let id)? = open else { return }
        lastTyped = Date()
        store.update(id, change)
        refreshTabs()
    }

    private func toggle(_ ref: TaskRef) {
        store.update(ref.noteID) { $0.body = Checklist.toggleTask(in: $0.body, line: ref.task.line) }
        tasksView.load(store.allTasks(), notes: store.notes, edge: store.settings.edge)
        refreshTabs()
    }

    func newNote(kind: NoteKind = .note) {
        let n = store.add(kind: kind)
        relayout()
        show(.note(n.id), focus: true)
        noteView.focusTitle()
    }

    private func archiveOpen() {
        guard case .note(let id)? = open else { return }
        store.update(id) { $0.archived = true; $0.pinned = false }
        if store.notes.isEmpty { close() } else { show(.note(store.notes[0].id), focus: true) }
        relayout()
    }

    func restore(_ id: UUID) {
        store.update(id) { $0.archived = false }
        relayout()
        show(.note(id), focus: true)
    }

    func setEdge(_ e: Edge) {
        close()
        store.updateSettings { $0.edge = e }
        relayout()
    }

    func toggleTabs() {
        close()
        store.updateSettings { $0.tabsHidden.toggle() }
        relayout()
    }

    func setSharing(_ hide: Bool) {
        store.updateSettings { $0.hideFromScreenSharing = hide }
        applySharing()
    }

    private func handleMenu(_ event: NSEvent) {
        let menu = NSMenu()
        menu.addItem(ActionItem("New Note") { [weak self] in self?.newNote() })
        menu.addItem(ActionItem("New To-do List") { [weak self] in self?.newNote(kind: .todo) })
        menu.addItem(ActionItem("All Tasks") { [weak self] in self?.show(.tasks, focus: true) })
        NSMenu.popUpContextMenu(menu, with: event, for: handleView)
    }

    private func chipMenu(_ kind: TabKind, _ event: NSEvent) {
        guard case .note(let id) = kind, let note = store.note(id) else { return }
        let t = Target.note(id)
        let menu = NSMenu()
        let colors = Palette.names.enumerated().map { c, name in
            ActionItem(name, on: c == note.color, image: Icons.dot(Theme.note(c))) { [weak self] in
                self?.store.update(id) { $0.color = c }
                if self?.open == t { self?.noteView.color = c }
                self?.refreshTabs()
            }
        }
        menu.addItem(submenu("Color", colors))
        menu.addItem(ActionItem(note.pinned ? "Let It Tuck Away" : "Keep Open") { [weak self] in
            self?.store.update(id) { $0.pinned.toggle() }
            if self?.open == t { self?.noteView.pinned = !note.pinned }
        })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Move to Archive") { [weak self] in
            guard let self else { return }
            self.store.update(id) { $0.archived = true; $0.pinned = false }
            if self.open == t {
                if let first = self.store.notes.first { self.show(.note(first.id), focus: false) } else { self.show(.tasks, focus: false) }
            }
            self.relayout()
        })
        NSMenu.popUpContextMenu(menu, with: event, for: shell)
    }

    /// For the demo screenshot: the panel open on one note.
    func showDemo(_ index: Int) {
        holdOpen = true
        if index < store.notes.count { show(.note(store.notes[index].id), focus: false) }
    }
}
