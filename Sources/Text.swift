// Tasks inside a note's text.
//
// A task is a line that starts with an empty box or a ticked box. Typing "[] " at the
// start of a line makes one. A task can end with a time, like "Call the bank @15:00"
// or "@31/12 9:30" or "@2027-01-04 9:30"; its tab glows from then until it is ticked.
// A bare time is turned into a dated one when you press Return or close the note.

import Foundation

enum Checklist {
    static let open = "\u{2610}"   // ☐
    static let done = "\u{2611}"   // ☑

    static func isTask(_ line: String) -> Bool { line.hasPrefix(open) || line.hasPrefix(done) }
    static func isDone(_ line: String) -> Bool { line.hasPrefix(done) }

    /// The line without its box.
    static func text(of line: String) -> String {
        guard isTask(line) else { return line }
        var s = String(line.dropFirst())
        if s.hasPrefix(" ") { s.removeFirst() }
        return s
    }

    static func toggled(_ line: String) -> String {
        if line.hasPrefix(open) { return done + line.dropFirst() }
        if line.hasPrefix(done) { return open + line.dropFirst() }
        return line
    }

    /// Markers typed at the start of a line, and the box each becomes.
    static let markers: [(String, String)] = [("[ ] ", open + " "), ("[] ", open + " "),
                                              ("[x] ", done + " "), ("[X] ", done + " ")]

    static func normalizedLine(_ line: String) -> String {
        for (marker, box) in markers where line.hasPrefix(marker) {
            return box + line.dropFirst(marker.count)
        }
        return line
    }

    static func normalize(_ text: String) -> String {
        text.components(separatedBy: "\n").map(normalizedLine).joined(separator: "\n")
    }

    static func clearDone(_ text: String) -> String {
        text.components(separatedBy: "\n").filter { !isDone($0) }.joined(separator: "\n")
    }

    static func counts(_ text: String) -> (done: Int, total: Int) {
        let lines = text.components(separatedBy: "\n")
        return (lines.filter(isDone).count, lines.filter(isTask).count)
    }

    // MARK: Tasks and times

    struct Task: Equatable {
        var line: Int        // line number in the note, from 0
        var text: String     // without the box and the time
        var done: Bool
        var due: Date?
    }

    static func tasks(in text: String, now: Date = Date(), calendar: Calendar = .current) -> [Task] {
        var out: [Task] = []
        for (i, line) in text.components(separatedBy: "\n").enumerated() where isTask(line) {
            let body = self.text(of: line)
            let (rest, due) = splitDue(body, now: now, calendar: calendar)
            out.append(Task(line: i, text: rest, done: isDone(line), due: due))
        }
        return out
    }

    static func toggleTask(in text: String, line: Int) -> String {
        var lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(line) else { return text }
        lines[line] = toggled(lines[line])
        return lines.joined(separator: "\n")
    }

    /// True when an open task's time has come.
    static func isDue(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        tasks(in: text, now: now, calendar: calendar).contains { !$0.done && ($0.due.map { $0 <= now } ?? false) }
    }

    private static let dueRegex = try! NSRegularExpression(pattern:
        #"\s@(?:(\d{4})-(\d{1,2})-(\d{1,2})|(\d{1,2})[/.](\d{1,2}))?(?:\s*(\d{1,2}):(\d{2}))?\s*$"#)

    /// Splits "Call the bank @15:00" into ("Call the bank", today at 15:00).
    static func splitDue(_ s: String, now: Date = Date(), calendar: Calendar = .current) -> (String, Date?) {
        let ns = s as NSString
        guard let m = dueRegex.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return (s, nil) }
        func group(_ i: Int) -> Int? {
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : Int(ns.substring(with: r))
        }
        let hasDate = group(1) != nil || group(4) != nil
        let hasTime = group(6) != nil
        guard hasDate || hasTime else { return (s, nil) }
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        var c = DateComponents()
        if let y = group(1) {
            c.year = y; c.month = group(2); c.day = group(3)
        } else if let d = group(4) {
            c.year = today.year; c.month = group(5); c.day = d
        } else {
            c.year = today.year; c.month = today.month; c.day = today.day
        }
        c.hour = group(6) ?? 9
        c.minute = group(7) ?? 0
        guard (c.hour ?? 0) < 24, (c.minute ?? 0) < 60, (c.month ?? 0) >= 1, (c.month ?? 0) <= 12,
              (c.day ?? 0) >= 1, (c.day ?? 0) <= 31,
              var date = calendar.date(from: c), calendar.component(.day, from: date) == c.day
        else { return (s, nil) }
        // "31/1" written in December means next January.
        if group(4) != nil, date < now.addingTimeInterval(-60 * 86400),
           let next = calendar.date(byAdding: .year, value: 1, to: date) {
            date = next
        }
        let rest = ns.substring(to: m.range.location).trimmingCharacters(in: .whitespaces)
        return (rest, date)
    }

    /// Writes a bare "@15:00" on a task line as "@27/12 15:00": today if that time is
    /// still ahead, otherwise tomorrow. Other lines are left as they are.
    static func expandTimes(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> String {
        let bare = try! NSRegularExpression(pattern: #"\s@(\d{1,2}):(\d{2})\s*$"#)
        let lines = text.components(separatedBy: "\n").map { line -> String in
            guard isTask(line) else { return line }
            let ns = line as NSString
            guard let m = bare.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  let h = Int(ns.substring(with: m.range(at: 1))), let min = Int(ns.substring(with: m.range(at: 2))),
                  h < 24, min < 60,
                  var date = calendar.date(bySettingHour: h, minute: min, second: 0, of: now)
            else { return line }
            if date <= now, let next = calendar.date(byAdding: .day, value: 1, to: date) { date = next }
            let d = calendar.dateComponents([.day, .month], from: date)
            let stamp = String(format: " @%d/%d %d:%02d", d.day ?? 1, d.month ?? 1, h, min)
            return ns.substring(to: m.range.location) + stamp
        }
        return lines.joined(separator: "\n")
    }

    /// "15:00", "Tomorrow 9:00" or "31/12 9:00".
    static func describe(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let t = calendar.dateComponents([.hour, .minute, .day, .month], from: date)
        let time = String(format: "%d:%02d", t.hour ?? 0, t.minute ?? 0)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "Tomorrow " + time
        }
        return "\(t.day ?? 1)/\(t.month ?? 1) " + time
    }
}
