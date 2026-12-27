// Runs the tabs and the panel that slides out: hover, click, open, tuck away.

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
    let strip: StripPanel
    let stripView = TabStripView(frame: .zero)
    let panel: NotePanel
    let noteView = NoteView(frame: NSRect(origin: .zero, size: Layout.noteSize))
    let tasksView = TasksView(frame: NSRect(origin: .zero, size: Layout.noteSize))

    private(set) var open: Target?
    private var lastOpened: Target?
    private var expanded = false
    /// The open panel sits beside the tab names (it opened, or was moved, while they showed).
    private var beside = false
    private var hoverIndex: Int?
    private var hoverSince = Date()
    private var lastInside = Date()
    private var lastTyped = Date.distantPast
    private var menuDepth = 0
    private var timer: Timer?
    private var ticks = 0
    private var clickMonitor: Any?
    /// Keeps the tab names showing, for the demo screenshot.
    var holdExpanded = false

    init(store: Store) {
        self.store = store
        let style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        strip = StripPanel(contentRect: .zero, styleMask: style, backing: .buffered, defer: false)
        panel = NotePanel(contentRect: NSRect(origin: .zero, size: Layout.noteSize), styleMask: style, backing: .buffered, defer: false)
        super.init()
        for p in [strip as NSPanel, panel as NSPanel] {
            p.isFloatingPanel = true
            p.level = .floating
            p.backgroundColor = .clear
            p.isOpaque = false
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            p.hidesOnDeactivate = false
            p.isMovable = false
            p.isReleasedWhenClosed = false
            p.animationBehavior = .none
        }
        strip.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        strip.hasShadow = false
        strip.contentView = stripView
        panel.hasShadow = true
        panel.contentView = noteView

        stripView.onClick = { [weak self] i in self?.click(i) }
        stripView.onRightClick = { [weak self] i, e in self?.tabMenu(i, e) }
        wireViews()

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        nc.addObserver(self, selector: #selector(menuBegan), name: NSMenu.didBeginTrackingNotification, object: nil)
        nc.addObserver(self, selector: #selector(menuEnded), name: NSMenu.didEndTrackingNotification, object: nil)
    }

    func start() {
        relayout()
        let t = Timer(timeInterval: 0.12, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = 0.04
        RunLoop.main.add(t, forMode: .common)
        timer = t
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.open != nil, !self.isPinned else { return }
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

    var items: [TabItem] {
        let now = Date()
        let tasks = store.allTasks()
        let openCount = tasks.filter { !$0.task.done }.count
        let anyDue = tasks.contains { !$0.task.done && ($0.task.due.map { $0 <= now } ?? false) }
        var out = [TabItem(kind: .tasks, title: "All tasks", color: Theme.tasksColor,
                           badge: openCount > 0 ? "\(openCount)" : nil, glowing: anyDue)]
        for n in store.notes {
            let c = Checklist.counts(n.body)
            out.append(TabItem(kind: .note(n.id), title: n.displayTitle, color: n.color,
                               badge: c.total > 0 ? "\(c.done)/\(c.total)" : nil,
                               glowing: Checklist.isDue(n.body, now: now)))
        }
        out.append(TabItem(kind: .add, title: "New note", color: Theme.tasksColor))
        return out
    }

    func geometry(count: Int) -> StripGeometry {
        StripGeometry(edge: store.settings.edge, count: count, area: screen?.visibleFrame ?? .zero)
    }

    private func tabIndex(of target: Target) -> Int? {
        switch target {
        case .tasks: return 0
        case .note(let id): return store.notes.firstIndex { $0.id == id }.map { $0 + 1 }
        }
    }

    private var isPinned: Bool {
        if case .note(let id)? = open { return store.note(id)?.pinned == true }
        return false
    }

    func relayout() {
        let list = items
        let g = geometry(count: list.count)
        stripView.geometry = g
        stripView.items = list
        stripView.expanded = expanded
        stripView.active = open?.tab
        if expanded, open != nil { beside = true }
        strip.setFrame(g.stripFrame(expanded: expanded), display: true)
        if store.settings.tabsHidden { strip.orderOut(nil) } else { strip.orderFrontRegardless() }
        if let t = open, let i = tabIndex(of: t) {
            panel.setFrame(g.noteFrame(tab: i, size: Layout.noteSize, open: true, besideLabels: beside), display: true)
            noteView.edge = g.edge
            tasksView.edge = g.edge
        }
        applySharing()
    }

    private func refreshTabs() { stripView.items = items }

    func applySharing() {
        let type: NSWindow.SharingType = store.settings.hideFromScreenSharing ? .none : .readOnly
        strip.sharingType = type
        panel.sharingType = type
    }

    // MARK: Hover

    @objc private func tick() {
        ticks += 1
        let now = Date()
        if ticks % 16 == 0 { refreshTabs(); if case .note(_)? = open { noteView.textView.restyle() } }
        stripView.pulse = 0.5 + 0.5 * CGFloat(sin(now.timeIntervalSinceReferenceDate * 3))
        guard !store.settings.tabsHidden || open != nil else { return }

        let p = NSEvent.mouseLocation
        var hit = strip.frame.insetBy(dx: -1, dy: -1)
        // Along the top the pointer stops in the menu bar, above the tabs.
        if store.settings.edge == .top, let s = screen { hit.size.height = s.frame.maxY - hit.minY + 1 }
        let inStrip = !store.settings.tabsHidden && strip.isVisible && hit.contains(p)
        let inPanel = panel.isVisible && panel.frame.insetBy(dx: -16, dy: -16).contains(p)

        if inStrip != expanded, !holdExpanded, menuDepth == 0 {
            expanded = inStrip
            if !inStrip { hoverIndex = nil; stripView.hovered = nil }
            if inStrip, open != nil, !beside {
                // Make room for the names: the open panel steps aside, and stays there.
                beside = true
                if let t = open, let i = tabIndex(of: t) {
                    let to = geometry(count: items.count).noteFrame(tab: i, size: Layout.noteSize, open: true, besideLabels: true)
                    NSAnimationContext.runAnimationGroup { c in
                        c.duration = 0.14
                        self.panel.animator().setFrame(to, display: true)
                    }
                }
            }
            relayout()
        }
        if inStrip {
            let local = stripView.convert(strip.convertPoint(fromScreen: p), from: nil)
            let i = stripView.geometry.tabIndex(atLocal: local)
            if i != hoverIndex {
                hoverIndex = i
                hoverSince = now
                stripView.hovered = i
            } else if let i, now.timeIntervalSince(hoverSince) > 0.16, let t = target(at: i), t != open {
                show(t, focus: false)
            }
        }
        if inStrip || inPanel { lastInside = now }
        if open != nil, !isPinned, menuDepth == 0,
           now.timeIntervalSince(lastInside) > 0.7, now.timeIntervalSince(lastTyped) > 1.5 {
            close()
        }
    }

    private func target(at i: Int) -> Target? {
        let notes = store.notes
        if i == 0 { return .tasks }
        if i - 1 < notes.count { return .note(notes[i - 1].id) }
        return nil
    }

    private func click(_ i: Int) {
        guard let t = target(at: i) else { return newNote() }
        if t == open, panel.isKeyWindow { close() } else { show(t, focus: true) }
    }

    @objc private func menuBegan(_ n: Notification) { menuDepth += 1 }
    @objc private func menuEnded(_ n: Notification) {
        menuDepth = max(0, menuDepth - 1)
        lastInside = Date()
    }

    @objc private func screensChanged(_ n: Notification) { relayout() }

    // MARK: Open and close

    func show(_ t: Target, focus: Bool) {
        guard let i = tabIndex(of: t) else { return }
        let g = geometry(count: items.count)
        let wasShowing = open != nil && panel.isVisible
        if !wasShowing { beside = expanded }
        let frame = g.noteFrame(tab: i, size: Layout.noteSize, open: true, besideLabels: beside)
        if t != open {
            switch t {
            case .note(let id):
                guard let note = store.note(id) else { return }
                noteView.load(note, edge: g.edge)
                if panel.contentView !== noteView { panel.contentView = noteView }
            case .tasks:
                tasksView.load(store.allTasks(), notes: store.notes, edge: g.edge)
                if panel.contentView !== tasksView { panel.contentView = tasksView }
            }
        }
        open = t
        lastOpened = t
        lastInside = Date()
        stripView.active = t.tab
        applySharing()
        if wasShowing {
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.12
                self.panel.animator().setFrame(frame, display: true)
                self.panel.animator().alphaValue = 1
            }
        } else {
            panel.setFrame(g.noteFrame(tab: i, size: Layout.noteSize, open: false, besideLabels: beside), display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.18
                c.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.panel.animator().setFrame(frame, display: true)
                self.panel.animator().alphaValue = 1
            }
        }
        panel.invalidateShadow()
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
        stripView.active = nil
        if case .note(let id) = t {
            // A bare "@15:00" gets its date once the note is put away.
            store.update(id) { $0.body = Checklist.expandTimes($0.body) }
        }
        store.saveNow()
        let end = tabIndex(of: t).map {
            geometry(count: items.count).noteFrame(tab: $0, size: Layout.noteSize, open: false, besideLabels: beside)
        } ?? panel.frame
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.16
            c.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.panel.animator().setFrame(end, display: true)
            self.panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.open == nil else { return }
            self.panel.orderOut(nil)
        })
        refreshTabs()
    }

    func toggleLast() {
        if open != nil { return close() }
        if let t = lastOpened, tabIndex(of: t) != nil { return show(t, focus: true) }
        if let first = store.notes.first { return show(.note(first.id), focus: true) }
        newNote()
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
        close()
        store.update(id) { $0.archived = true; $0.pinned = false }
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

    func appearanceChanged() {
        stripView.needsDisplay = true
        noteView.textView.restyle()
        noteView.needsDisplay = true
        tasksView.needsDisplay = true
    }

    private func tabMenu(_ i: Int, _ event: NSEvent) {
        guard let t = target(at: i), case .note(let id) = t, let note = store.note(id) else { return }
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
            if self?.open == t { self?.noteView.pinned = !note.pinned } else { self?.show(t, focus: false) }
        })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Move to Archive") { [weak self] in
            if self?.open == t { self?.close() }
            self?.store.update(id) { $0.archived = true; $0.pinned = false }
            self?.relayout()
        })
        NSMenu.popUpContextMenu(menu, with: event, for: stripView)
    }

    /// For the demo screenshot: tab names showing and one note open.
    func showDemo(_ index: Int) {
        holdExpanded = true
        expanded = true
        relayout()
        stripView.hovered = index + 1
        if index < store.notes.count { show(.note(store.notes[index].id), focus: false) }
    }
}
