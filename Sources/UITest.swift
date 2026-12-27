// `tuck uitest`: runs the real app with a throwaway notes folder, types into a note the
// way a person would, and checks what got saved. Used by the build on every push.

import AppKit

final class UITest: NSObject, NSApplicationDelegate {
    private var store: Store!
    private var controller: Controller!
    private var failures: [String] = []
    private var count = 0
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tuck-uitest-\(UUID().uuidString)")

    private func check(_ ok: Bool, _ name: String) {
        count += 1
        if !ok { failures.append(name) }
        print((ok ? "ok   " : "FAIL ") + name)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = Store(dir: dir)
        controller = Controller(store: store)
        controller.start()
        steps(Array(script.reversed()))
    }

    /// Runs each step a moment after the one before, so the app can draw and animate.
    private func steps(_ remaining: [() -> Void]) {
        var rest = remaining
        guard let next = rest.popLast() else { return finish() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            next()
            self.steps(rest)
        }
    }

    private var tv: ChecklistTextView { controller.noteView.textView }
    private var body: String {
        guard case .note(let id)? = controller.open else { return "" }
        return store.note(id)?.body ?? ""
    }
    private func type(_ s: String) { tv.insertText(s, replacementRange: tv.selectedRange()) }

    private lazy var script: [() -> Void] = [
        {
            self.controller.newNote()
            self.check(self.store.notes.count == 1, "New note adds a note")
            self.check(self.controller.panel.isVisible, "the note slides out")
            self.check(self.controller.panel.sharingType == .none, "hidden from screen sharing by default")
        },
        {
            self.controller.noteView.titleField.stringValue = "Errands"
            self.controller.noteView.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
            self.check(self.store.notes.first?.title == "Errands", "the title is saved")
            self.controller.noteView.focusBody()
            self.type("[] ")
            self.check(self.body == Checklist.open + " ", "typing [] and a space makes a box: \(self.body.debugDescription)")
        },
        {
            self.type("Buy milk @18:00")
            self.tv.insertNewline(nil)
            let lines = self.body.components(separatedBy: "\n")
            let expected = Checklist.expandTimes(Checklist.open + " Buy milk @18:00")
            self.check(lines.first == expected, "Return dates a bare time: \(lines.first.debugDescription)")
            self.check(lines.count == 2 && lines[1] == Checklist.open + " ", "Return starts the next task")
            self.type("Call the bank")
            self.tv.insertNewline(nil)
            self.tv.insertNewline(nil)
            self.check(self.body.hasSuffix("Call the bank\n"), "Return on an empty task ends the list: \(self.body.debugDescription)")
            self.type("Plain line")
            self.check(self.body.hasSuffix("\nPlain line"), "plain lines stay plain")
        },
        {
            let tasks = self.store.allTasks()
            self.check(tasks.count == 2, "two tasks in All tasks")
            if let first = tasks.first { self.controller.tasksView.onToggle?(first) }
            self.check(self.store.allTasks().first?.task.done == true, "ticking in All tasks ticks the note")
            self.check(Checklist.counts(self.store.notes[0].body).done == 1, "the note shows it ticked")
        },
        {
            self.controller.newNote(kind: .todo)
            self.check(self.controller.shell.page === self.controller.noteView, "a new note switches the panel to it")
            self.controller.noteView.focusBody()
            self.type("Passports")
            self.tv.insertNewline(nil)
            self.type("Chargers")
            let b = self.body
            self.check(b == "\(Checklist.open) Passports\n\(Checklist.open) Chargers", "a to-do list makes every line a task: \(b.debugDescription)")
        },
        {
            self.controller.close()
            self.check(self.controller.open == nil, "Esc or close tucks the note away")
        },
        {
            self.check(!self.controller.panel.isVisible, "the panel is gone after tucking away")
            self.controller.setEdge(.left)
            let area = self.controller.screen?.visibleFrame ?? .zero
            self.check(abs(self.controller.handle.frame.minX - area.minX) < 1, "the handle moves to the left edge")
            self.controller.show(.tasks, focus: true)
        },
        {
            self.check(self.controller.shell.page === self.controller.tasksView, "All tasks opens")
            self.check(self.controller.panel.frame.minX >= self.area().minX, "All tasks is on screen")
            self.controller.close()
            self.store.saveNow()
            let again = Store(dir: self.dir)
            self.check(again.notes.count == 2 && again.notes[0].title == "Errands", "everything is on disk")
        },
    ]

    private func area() -> CGRect { controller.screen?.visibleFrame ?? .zero }

    private func finish() {
        try? FileManager.default.removeItem(at: dir)
        if failures.isEmpty {
            print("uitest: all \(count) checks passed")
            exit(0)
        }
        print("uitest: \(failures.count) of \(count) checks failed")
        exit(1)
    }
}

func runUITest() -> Never {
    let app = NSApplication.shared
    let test = UITest()
    app.delegate = test
    app.setActivationPolicy(.accessory)
    DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
        print("uitest: timed out")
        exit(1)
    }
    app.run()
    exit(1)
}
