// The notes, their settings, and saving them to disk.
//
// Everything lives in one JSON file, ~/Library/Application Support/Tuck/notes.json
// (or $TUCK_HOME/notes.json), saved a moment after every change.

import Foundation

enum Edge: String, Codable, CaseIterable {
    case left, right, top, bottom

    /// Tabs stack top to bottom on the left and right edges, side by side on the others.
    var isVertical: Bool { self == .left || self == .right }

    var title: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .top: return "Top"
        case .bottom: return "Bottom"
        }
    }
}

enum AppearanceChoice: String, Codable, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: return "Match System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// What a note is for. A to-do list starts every new line as a task.
enum NoteKind: String, Codable, CaseIterable {
    case note, todo

    var title: String { self == .note ? "Note" : "To-do List" }
}

enum Palette {
    static let names = ["Clay", "Mustard", "Sage", "Sky", "Lilac", "Graphite"]
    static let hexes: [UInt32] = [0xE07A5F, 0xE3A93B, 0x7FAE8E, 0x5B9BD5, 0xA084D6, 0x8A8780]

    static func clamp(_ i: Int) -> Int { ((i % hexes.count) + hexes.count) % hexes.count }
}

struct Note: Codable, Equatable {
    var id = UUID()
    var title = ""
    var body = ""
    var color = 0
    var kind = NoteKind.note
    var pinned = false
    var archived = false
    var created = Date()
    var updated = Date()

    init(title: String = "", body: String = "", color: Int = 0, kind: NoteKind = .note) {
        self.title = title
        self.body = body
        self.color = color
        self.kind = kind
    }

    enum CodingKeys: String, CodingKey { case id, title, body, color, kind, pinned, archived, created, updated }

    // Every field is optional on disk, so older and newer files still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        body = (try? c.decode(String.self, forKey: .body)) ?? ""
        color = Palette.clamp((try? c.decode(Int.self, forKey: .color)) ?? 0)
        kind = (try? c.decode(NoteKind.self, forKey: .kind)) ?? .note
        pinned = (try? c.decode(Bool.self, forKey: .pinned)) ?? false
        archived = (try? c.decode(Bool.self, forKey: .archived)) ?? false
        created = (try? c.decode(Date.self, forKey: .created)) ?? Date()
        updated = (try? c.decode(Date.self, forKey: .updated)) ?? Date()
    }

    /// The title, or the first line of the note when it has none.
    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        for line in body.components(separatedBy: .newlines) {
            let s = Checklist.text(of: line).trimmingCharacters(in: .whitespaces)
            if !s.isEmpty { return String(s.prefix(40)) }
        }
        return "Untitled"
    }
}

struct Settings: Codable, Equatable {
    var edge = Edge.right
    var appearance = AppearanceChoice.system
    var hideFromScreenSharing = true
    var tabsHidden = false

    init() {}

    enum CodingKeys: String, CodingKey { case edge, appearance, hideFromScreenSharing, tabsHidden }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        edge = (try? c.decode(Edge.self, forKey: .edge)) ?? .right
        appearance = (try? c.decode(AppearanceChoice.self, forKey: .appearance)) ?? .system
        hideFromScreenSharing = (try? c.decode(Bool.self, forKey: .hideFromScreenSharing)) ?? true
        tabsHidden = (try? c.decode(Bool.self, forKey: .tabsHidden)) ?? false
    }
}

struct Library: Codable {
    var version = 1
    var notes: [Note] = []
    var settings = Settings()

    init() {}

    enum CodingKeys: String, CodingKey { case version, notes, settings }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decode(Int.self, forKey: .version)) ?? 1
        notes = try c.decode([Note].self, forKey: .notes)
        settings = (try? c.decode(Settings.self, forKey: .settings)) ?? Settings()
    }
}

final class Store {
    let dir: URL
    private(set) var library = Library()
    /// True when there was no notes file yet: the first launch.
    private(set) var isNew = true
    private var pending: DispatchWorkItem?

    var file: URL { dir.appendingPathComponent("notes.json") }

    init(dir: URL) {
        self.dir = dir
        load()
    }

    static func defaultDir() -> URL {
        if let custom = ProcessInfo.processInfo.environment["TUCK_HOME"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Tuck", isDirectory: true)
    }

    private func load() {
        guard let data = try? Data(contentsOf: file) else { return }
        isNew = false
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let lib = try? decoder.decode(Library.self, from: data) {
            library = lib
            return
        }
        // Never write over a file we couldn't read: keep a copy beside it.
        let stamp = Int(Date().timeIntervalSince1970)
        try? FileManager.default.copyItem(at: file, to: dir.appendingPathComponent("notes-unreadable-\(stamp).json"))
    }

    func saveNow() {
        pending?.cancel()
        pending = nil
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(library).write(to: file, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            NSLog("Tuck: could not save notes: \(error)")
        }
    }

    /// Saves a moment after the last change, so typing doesn't write on every key.
    func scheduleSave() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    var settings: Settings { library.settings }
    var notes: [Note] { library.notes.filter { !$0.archived } }
    var archived: [Note] { library.notes.filter { $0.archived } }

    func note(_ id: UUID) -> Note? { library.notes.first { $0.id == id } }

    func update(_ id: UUID, _ change: (inout Note) -> Void) {
        guard let i = library.notes.firstIndex(where: { $0.id == id }) else { return }
        var n = library.notes[i]
        change(&n)
        guard n != library.notes[i] else { return }
        n.updated = Date()
        library.notes[i] = n
        scheduleSave()
    }

    @discardableResult
    func add(title: String = "", body: String = "", color: Int? = nil, kind: NoteKind = .note) -> Note {
        let n = Note(title: title, body: body, color: Palette.clamp(color ?? library.notes.count), kind: kind)
        library.notes.append(n)
        scheduleSave()
        return n
    }

    func updateSettings(_ change: (inout Settings) -> Void) {
        change(&library.settings)
        scheduleSave()
    }

    /// Every task line in the notes that are not archived, in tab order.
    func allTasks() -> [TaskRef] {
        notes.flatMap { n in
            Checklist.tasks(in: n.body).map { TaskRef(noteID: n.id, task: $0) }
        }
    }
}

struct TaskRef: Equatable {
    var noteID: UUID
    var task: Checklist.Task
}
