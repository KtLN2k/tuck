// What you see: the tabs along the edge, the note that slides out, and the list of
// all tasks. The same views draw the screenshots (see Render.swift).

import AppKit

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    static func dynamic(light: UInt32, dark: UInt32, alpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { a in a.isDark ? NSColor(hex: dark, alpha: alpha) : NSColor(hex: light, alpha: alpha) }
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

enum Theme {
    static func note(_ i: Int) -> NSColor { NSColor(hex: Palette.hexes[Palette.clamp(i)]) }
    static let paper = NSColor.dynamic(light: 0xFCFAF5, dark: 0x252422)
    static let line = NSColor.dynamic(light: 0x000000, dark: 0xFFFFFF, alpha: 0.10)
    static let ink = NSColor.dynamic(light: 0x24231F, dark: 0xEEEBE5)
    static let inkSoft = NSColor.dynamic(light: 0x8C887F, dark: 0x9A968E)
    static let due = NSColor.dynamic(light: 0xD1462F, dark: 0xF2674C)
    static let bodyFont = NSFont.systemFont(ofSize: 14)
    static let boxFont = NSFont.systemFont(ofSize: 17)
    static let titleFont = NSFont.systemFont(ofSize: 15, weight: .semibold)
    static let tabFont = NSFont.systemFont(ofSize: 12.5, weight: .medium)
    static let smallFont = NSFont.systemFont(ofSize: 11.5)
    static let tasksColor = 5
}

func symbol(_ name: String, _ size: CGFloat = 13, weight: NSFont.Weight = .medium) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: weight))
}

enum Icons {
    static func dot(_ color: NSColor, size: CGFloat = 11) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            color.setFill()
            NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
    }

    /// The menu bar icon: a page with two tabs on its right edge.
    static func statusImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let page = NSBezierPath(roundedRect: NSRect(x: 2.5, y: 2.5, width: 10.5, height: 13), xRadius: 2.2, yRadius: 2.2)
            page.lineWidth = 1.5
            page.stroke()
            NSBezierPath(roundedRect: NSRect(x: 14, y: 10, width: 2.6, height: 5.5), xRadius: 1.2, yRadius: 1.2).fill()
            NSBezierPath(roundedRect: NSRect(x: 14, y: 3.5, width: 2.6, height: 4.5), xRadius: 1.2, yRadius: 1.2).fill()
            for y in [10.5, 7.0] { NSBezierPath(rect: NSRect(x: 5, y: y, width: 5.5, height: 1.3)).fill() }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, key: String = "", mods: NSEvent.ModifierFlags = [], on: Bool = false,
         image: NSImage? = nil, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
        if !key.isEmpty { keyEquivalentModifierMask = mods }
        state = on ? .on : .off
        self.image = image
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { handler() }
}

func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
    let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    let menu = NSMenu(title: title)
    items.forEach { menu.addItem($0) }
    parent.submenu = menu
    return parent
}

/// Rect `r` stretched toward the screen edge, so a rounded shape clipped to `r`
/// is rounded only on the side facing into the screen. `r` is in a flipped view.
func stretchedTowardEdge(_ r: CGRect, _ edge: Edge, by d: CGFloat) -> CGRect {
    switch edge {
    case .right: return CGRect(x: r.minX, y: r.minY, width: r.width + d, height: r.height)
    case .left: return CGRect(x: r.minX - d, y: r.minY, width: r.width + d, height: r.height)
    case .top: return CGRect(x: r.minX, y: r.minY - d, width: r.width, height: r.height + d)
    case .bottom: return CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height + d)
    }
}

/// A thin band of `r` along the side that faces the screen edge (flipped view).
func band(_ r: CGRect, _ edge: Edge, _ t: CGFloat) -> CGRect {
    switch edge {
    case .right: return CGRect(x: r.maxX - t, y: r.minY, width: t, height: r.height)
    case .left: return CGRect(x: r.minX, y: r.minY, width: t, height: r.height)
    case .top: return CGRect(x: r.minX, y: r.minY, width: r.width, height: t)
    case .bottom: return CGRect(x: r.minX, y: r.maxY - t, width: r.width, height: t)
    }
}

// MARK: - Tabs

enum TabKind: Equatable {
    case tasks
    case note(UUID)
    case add
}

struct TabItem: Equatable {
    var kind: TabKind
    var title: String
    var color: Int
    var badge: String? = nil
    var glowing = false

    var noteID: UUID? {
        if case .note(let id) = kind { return id }
        return nil
    }
}

final class TabStripView: NSView {
    var geometry = StripGeometry(edge: .right, count: 0, area: .zero) { didSet { needsDisplay = true } }
    var items: [TabItem] = [] { didSet { if items != oldValue { needsDisplay = true } } }
    var expanded = false { didSet { needsDisplay = true } }
    var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
    var active: TabKind? { didSet { if active != oldValue { needsDisplay = true } } }
    /// 0...1, for tabs whose task time has come.
    var pulse: CGFloat = 1 { didSet { if items.contains(where: { $0.glowing }) { needsDisplay = true } } }
    var onClick: ((Int) -> Void)?
    var onRightClick: ((Int, NSEvent) -> Void)?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if let i = geometry.tabIndex(atLocal: convert(event.locationInWindow, from: nil)) { onClick?(i) }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let i = geometry.tabIndex(atLocal: convert(event.locationInWindow, from: nil)) { onRightClick?(i, event) }
    }

    override func draw(_ dirtyRect: NSRect) {
        for (i, item) in items.enumerated() {
            let r = geometry.tabRect(i, expanded: expanded)
            let isActive = item.kind == active
            if expanded {
                drawLabel(item, in: r, hot: hovered == i || isActive)
            } else {
                drawLine(item, in: r, active: isActive)
            }
        }
    }

    private func drawLine(_ item: TabItem, in r: CGRect, active: Bool) {
        var color: NSColor
        switch item.kind {
        case .add:
            // Only worth showing when there's nothing else to find.
            guard items.count <= 2 else { return }
            color = Theme.inkSoft.withAlphaComponent(0.45)
        case .tasks:
            color = Theme.inkSoft.withAlphaComponent(active ? 1 : 0.7)
        case .note:
            color = Theme.note(item.color).withAlphaComponent(active ? 1 : 0.88)
        }
        if item.glowing { color = Theme.due.withAlphaComponent(0.45 + 0.55 * pulse) }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: r).addClip()
        color.setFill()
        NSBezierPath(roundedRect: stretchedTowardEdge(r, geometry.edge, by: 4), xRadius: 3, yRadius: 3).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawLabel(_ item: TabItem, in r: CGRect, hot: Bool) {
        let e = geometry.edge
        var pill = e.isVertical ? r.insetBy(dx: 0, dy: 2) : r.insetBy(dx: 2, dy: 0)
        if !hot {  // the hovered tab reaches a little further out
            switch e {
            case .right: pill.origin.x += 12; pill.size.width -= 12
            case .left: pill.size.width -= 12
            case .top: pill.size.height -= 5
            case .bottom: pill.origin.y += 5; pill.size.height -= 5
            }
        }
        let accent: NSColor = {
            switch item.kind {
            case .note: return Theme.note(item.color)
            case .tasks: return Theme.ink
            case .add: return Theme.inkSoft
            }
        }()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: pill).addClip()
        let shape = NSBezierPath(roundedRect: stretchedTowardEdge(pill, e, by: 12), xRadius: 9, yRadius: 9)
        Theme.paper.setFill()
        shape.fill()
        if hot, item.kind != .add {
            accent.withAlphaComponent(0.16).setFill()
            shape.fill()
        }
        Theme.line.setStroke()
        shape.lineWidth = 1
        shape.stroke()
        if item.kind != .add {
            (item.glowing ? Theme.due.withAlphaComponent(0.45 + 0.55 * pulse) : accent).setFill()
            NSBezierPath(rect: band(pill, e, item.glowing ? 7 : 5)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        // The name, and on the right a count or a time.
        var text = pill.insetBy(dx: e.isVertical ? 0 : 10, dy: 0)
        switch e {
        case .right: text.origin.x += 12; text.size.width -= 12 + 5 + 10
        case .left: text.origin.x += 5 + 10; text.size.width -= 5 + 10 + 12
        case .top: text.origin.y += 5
        case .bottom: text.size.height -= 5
        }
        let font = Theme.tabFont
        let lineHeight = ceil(font.ascender - font.descender)
        var line = CGRect(x: text.minX, y: (text.midY - lineHeight / 2).rounded(), width: text.width, height: lineHeight)
        if let badge = item.badge, !badge.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [.font: Theme.smallFont, .foregroundColor: item.glowing ? Theme.due : Theme.inkSoft]
            let w = ceil((badge as NSString).size(withAttributes: attrs).width)
            (badge as NSString).draw(at: CGPoint(x: line.maxX - w, y: line.minY + 1), withAttributes: attrs)
            line.size.width -= w + 8
        }
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        para.alignment = e.isVertical ? .natural : .center
        let title: String
        switch item.kind {
        case .add: title = "+  New note"
        case .tasks: title = "\u{2713}  " + item.title
        case .note: title = item.title
        }
        (title as NSString).draw(in: line, withAttributes: [.font: font, .paragraphStyle: para,
                                                            .foregroundColor: item.kind == .add ? Theme.inkSoft : Theme.ink])
    }
}

// MARK: - Paper: the card behind a note and the task list

class PaperView: NSView {
    var edge: Edge = .right { didSet { needsLayout = true; needsDisplay = true } }
    var accent: NSColor = Theme.note(0) { didSet { needsDisplay = true } }
    /// A task's time has come: the card gets a colored rim.
    var glowing = false { didSet { if glowing != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { true }

    /// The area inside the colored band and the margins.
    var inner: CGRect {
        var r = bounds.insetBy(dx: 16, dy: 0)
        let s: CGFloat = 5
        switch edge {
        case .right: r.size.width -= s
        case .left: r.origin.x += s; r.size.width -= s
        case .top: r.origin.y += s; r.size.height -= s
        case .bottom: r.size.height -= s
        }
        return r
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14)
        Theme.paper.setFill()
        shape.fill()
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        accent.setFill()
        NSBezierPath(rect: band(bounds, edge, 5)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let rim = NSBezierPath(roundedRect: bounds.insetBy(dx: glowing ? 1 : 0.5, dy: glowing ? 1 : 0.5),
                               xRadius: 13.5, yRadius: 13.5)
        rim.lineWidth = glowing ? 2 : 1
        (glowing ? Theme.due : Theme.line).setStroke()
        rim.stroke()
    }
}

final class DotButton: NSButton {
    var color: NSColor = .gray { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5)).fill()
    }
}

func iconButton(_ name: String, _ target: AnyObject, _ action: Selector, tip: String) -> NSButton {
    let b = NSButton(frame: .zero)
    b.isBordered = false
    b.title = ""
    b.image = symbol(name)
    b.imagePosition = .imageOnly
    b.contentTintColor = Theme.inkSoft
    b.target = target
    b.action = action
    b.toolTip = tip
    return b
}

func textButton(_ title: String, _ target: AnyObject, _ action: Selector) -> NSButton {
    let b = NSButton(frame: .zero)
    b.isBordered = false
    b.attributedTitle = NSAttributedString(string: title, attributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: Theme.inkSoft])
    b.alignment = .left
    b.target = target
    b.action = action
    return b
}

// MARK: - The text of a note

final class ChecklistTextView: NSTextView {
    var accent: NSColor = Theme.note(0) { didSet { restyle() } }
    /// In a to-do list every new line starts as a task.
    var todoMode = false
    var onChange: ((String) -> Void)?
    var onEscape: (() -> Void)?
    private var adjusting = false

    private static let paragraph: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 3
        p.paragraphSpacing = 3
        p.baseWritingDirection = .natural
        return p
    }()
    static let baseAttributes: [NSAttributedString.Key: Any] = [
        .font: Theme.bodyFont, .foregroundColor: Theme.ink, .paragraphStyle: paragraph]
    private static let links = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    func setUp() {
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        drawsBackground = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        textContainerInset = NSSize(width: 2, height: 6)
        insertionPointColor = Theme.ink
        typingAttributes = Self.baseAttributes
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textContainer?.widthTracksTextView = true
        textContainer?.lineFragmentPadding = 4
    }

    override func didChangeText() {
        super.didChangeText()
        guard !adjusting else { return }
        adjusting = true
        convertMarker()
        restyle()
        adjusting = false
        onChange?(string)
    }

    /// "[] " typed at the start of a line becomes a box.
    private func convertMarker() {
        let ns = string as NSString
        let caret = selectedRange().location
        guard ns.length > 0, caret <= ns.length else { return }
        let para = ns.paragraphRange(for: NSRange(location: min(caret, ns.length - 1), length: 0))
        for (marker, box) in Checklist.markers {
            let m = (marker as NSString).length
            let r = NSRange(location: para.location, length: m)
            guard para.length >= m, caret == r.location + m, ns.substring(with: r) == marker else { continue }
            if shouldChangeText(in: r, replacementString: box) {
                replaceCharacters(in: r, with: box)
                didChangeText()
                setSelectedRange(NSRange(location: r.location + (box as NSString).length, length: 0))
            }
            return
        }
    }

    func restyle() {
        guard let storage = textStorage, !hasMarkedText() else { return }
        let ns = storage.string as NSString
        let full = NSRange(location: 0, length: ns.length)
        storage.beginEditing()
        storage.setAttributes(Self.baseAttributes, range: full)
        ns.enumerateSubstrings(in: full, options: .byParagraphs) { sub, r, _, _ in
            guard let line = sub, Checklist.isTask(line) else { return }
            storage.addAttributes([.foregroundColor: self.accent, .font: Theme.boxFont],
                                  range: NSRange(location: r.location, length: 1))
            if Checklist.isDone(line), r.length > 2 {
                storage.addAttributes([.foregroundColor: Theme.inkSoft,
                                       .strikethroughStyle: NSUnderlineStyle.single.rawValue],
                                      range: NSRange(location: r.location + 1, length: r.length - 1))
            } else if case let (_, due?) = Checklist.splitDue(Checklist.text(of: line)) {
                let start = (line as NSString).range(of: "@", options: .backwards).location
                guard start != NSNotFound, start < r.length else { return }
                storage.addAttributes([.foregroundColor: due <= Date() ? Theme.due : Theme.inkSoft],
                                      range: NSRange(location: r.location + start, length: r.length - start))
            }
        }
        Self.links?.enumerateMatches(in: storage.string, range: full) { m, _, _ in
            guard let m, let url = m.url else { return }
            storage.addAttribute(.link, value: url, range: m.range)
        }
        storage.endEditing()
        typingAttributes = Self.baseAttributes
        linkTextAttributes = [.foregroundColor: accent, .underlineStyle: NSUnderlineStyle.single.rawValue,
                              .cursor: NSCursor.pointingHand]
    }

    override func insertNewline(_ sender: Any?) {
        let ns = string as NSString
        let caret = selectedRange().location
        let para = ns.length == 0 ? NSRange(location: 0, length: 0)
                                  : ns.paragraphRange(for: NSRange(location: min(caret, ns.length - 1), length: 0))
        let line = ns.substring(with: para).trimmingCharacters(in: .newlines)
        let lineRange = NSRange(location: para.location, length: (line as NSString).length)
        guard Checklist.isTask(line) || todoMode else { return super.insertNewline(sender) }

        if Checklist.isTask(line), Checklist.text(of: line).trimmingCharacters(in: .whitespaces).isEmpty {
            // Return on an empty task ends the list.
            if shouldChangeText(in: lineRange, replacementString: "") {
                replaceCharacters(in: lineRange, with: "")
                didChangeText()
            }
            return
        }
        // "@15:00" becomes a dated time once the line is finished.
        let expanded = Checklist.expandTimes(line)
        if expanded != line, caret == lineRange.location + lineRange.length,
           shouldChangeText(in: lineRange, replacementString: expanded) {
            replaceCharacters(in: lineRange, with: expanded)
            didChangeText()
            setSelectedRange(NSRange(location: lineRange.location + (expanded as NSString).length, length: 0))
        }
        super.insertNewline(sender)
        insertText(Checklist.open + " ", replacementRange: selectedRange())
    }

    override func cancelOperation(_ sender: Any?) { onEscape?() }

    override func mouseDown(with event: NSEvent) {
        if let i = boxIndex(at: convert(event.locationInWindow, from: nil)) {
            let r = NSRange(location: i, length: 1)
            let box = (string as NSString).substring(with: r) == Checklist.open ? Checklist.done : Checklist.open
            if shouldChangeText(in: r, replacementString: box) {
                replaceCharacters(in: r, with: box)
                didChangeText()
            }
            return
        }
        super.mouseDown(with: event)
    }

    /// The box under a point, if the point is on one.
    private func boxIndex(at p: NSPoint) -> Int? {
        guard let lm = layoutManager, let tc = textContainer, !string.isEmpty else { return nil }
        let pt = NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y)
        var fraction: CGFloat = 0
        let g = lm.glyphIndex(for: pt, in: tc, fractionOfDistanceThroughGlyph: &fraction)
        let rect = lm.boundingRect(forGlyphRange: NSRange(location: g, length: 1), in: tc)
        guard rect.insetBy(dx: -4, dy: -3).contains(pt) else { return nil }
        let i = lm.characterIndexForGlyph(at: g)
        let ns = string as NSString
        guard i < ns.length, ns.paragraphRange(for: NSRange(location: i, length: 0)).location == i else { return nil }
        let ch = ns.substring(with: NSRange(location: i, length: 1))
        return ch == Checklist.open || ch == Checklist.done ? i : nil
    }

    func replaceAll(_ text: String) {
        let r = NSRange(location: 0, length: (string as NSString).length)
        if shouldChangeText(in: r, replacementString: text) {
            replaceCharacters(in: r, with: text)
            didChangeText()
        }
    }

    func appendTask() {
        window?.makeFirstResponder(self)
        let ns = string as NSString
        var insert = ns.length > 0 && !string.hasSuffix("\n") ? "\n" : ""
        if let last = string.components(separatedBy: "\n").last, last == Checklist.open + " " { insert = "" }
        else { insert += Checklist.open + " " }
        let end = NSRange(location: ns.length, length: 0)
        if !insert.isEmpty, shouldChangeText(in: end, replacementString: insert) {
            replaceCharacters(in: end, with: insert)
            didChangeText()
        }
        setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
        scrollRangeToVisible(selectedRange())
    }

    /// Puts a time on the task the caret is in, at the next full hour.
    func addTimeToCurrentTask() {
        let ns = string as NSString
        guard ns.length > 0 else { return }
        let para = ns.paragraphRange(for: NSRange(location: min(selectedRange().location, ns.length - 1), length: 0))
        let line = ns.substring(with: para).trimmingCharacters(in: .newlines)
        guard Checklist.isTask(line), Checklist.splitDue(Checklist.text(of: line)).1 == nil else { return }
        let next = Calendar.current.nextDate(after: Date(), matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? Date()
        let h = Calendar.current.component(.hour, from: next)
        let at = NSRange(location: para.location + (line as NSString).length, length: 0)
        let stamp = Checklist.expandTimes(line + String(format: " @%d:00", h))
        let addition = String(stamp.dropFirst(line.count))
        if shouldChangeText(in: at, replacementString: addition) {
            replaceCharacters(in: at, with: addition)
            didChangeText()
            setSelectedRange(NSRange(location: at.location + (addition as NSString).length, length: 0))
        }
    }

    /// The task line the caret is in, if any.
    var caretIsOnTask: Bool {
        let ns = string as NSString
        guard ns.length > 0 else { return false }
        let para = ns.paragraphRange(for: NSRange(location: min(selectedRange().location, ns.length - 1), length: 0))
        return Checklist.isTask(ns.substring(with: para))
    }
}

// MARK: - A note

final class NoteView: PaperView, NSTextFieldDelegate {
    private(set) var noteID: UUID?
    var color = 0 { didSet { accent = Theme.note(color); dot.color = accent; textView.accent = accent } }
    var pinned = false { didSet { updatePin() } }
    var kind = NoteKind.note { didSet { textView.todoMode = kind == .todo } }

    let dot = DotButton(frame: .zero)
    let titleField = NSTextField(string: "")
    let scroll = NSScrollView(frame: .zero)
    let textView = ChecklistTextView(frame: NSRect(x: 0, y: 0, width: 280, height: 300))
    private var pinButton: NSButton!
    private var moreButton: NSButton!
    private var taskButton: NSButton!
    private let countLabel = NSTextField(labelWithString: "")

    var onTitle: ((String) -> Void)?
    var onBody: ((String) -> Void)?
    var onColor: ((Int) -> Void)?
    var onKind: ((NoteKind) -> Void)?
    var onPin: ((Bool) -> Void)?
    var onArchive: (() -> Void)?
    var onEscape: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        dot.isBordered = false
        dot.title = ""
        dot.target = self
        dot.action = #selector(showColors(_:))
        dot.toolTip = "Color"

        titleField.isBordered = false
        titleField.drawsBackground = false
        titleField.focusRingType = .none
        titleField.font = Theme.titleFont
        titleField.textColor = Theme.ink
        titleField.placeholderString = "Untitled"
        titleField.usesSingleLineMode = true
        titleField.lineBreakMode = .byTruncatingTail
        titleField.cell?.isScrollable = true
        titleField.delegate = self

        pinButton = iconButton("pin", self, #selector(togglePin), tip: "Keep open")
        moreButton = iconButton("ellipsis.circle", self, #selector(showMore(_:)), tip: "More")
        taskButton = textButton("+ Task", self, #selector(addTask))
        countLabel.font = Theme.smallFont
        countLabel.textColor = Theme.inkSoft
        countLabel.alignment = .right

        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        textView.setUp()
        scroll.documentView = textView
        textView.onChange = { [weak self] s in self?.bodyChanged(s) }
        textView.onEscape = { [weak self] in self?.onEscape?() }

        let views: [NSView] = [dot, titleField, pinButton, moreButton, scroll, taskButton, countLabel]
        views.forEach { addSubview($0) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func load(_ note: Note, edge: Edge) {
        noteID = note.id
        self.edge = edge
        titleField.stringValue = note.title
        color = note.color
        kind = note.kind
        pinned = note.pinned
        textView.string = note.body
        textView.restyle()
        textView.undoManager?.removeAllActions()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.scroll(.zero)
        updateCount()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let r = inner
        dot.frame = CGRect(x: r.minX - 1, y: r.minY + 15, width: 16, height: 16)
        moreButton.frame = CGRect(x: r.maxX - 22, y: r.minY + 11, width: 24, height: 24)
        pinButton.frame = CGRect(x: r.maxX - 50, y: r.minY + 11, width: 24, height: 24)
        titleField.frame = CGRect(x: dot.frame.maxX + 8, y: r.minY + 12, width: pinButton.frame.minX - dot.frame.maxX - 14, height: 22)
        taskButton.frame = CGRect(x: r.minX - 2, y: r.maxY - 32, width: 70, height: 24)
        countLabel.frame = CGRect(x: r.maxX - 120, y: r.maxY - 28, width: 120, height: 16)
        scroll.frame = CGRect(x: r.minX - 6, y: r.minY + 44, width: r.width + 12, height: r.height - 44 - 36)
        textView.frame.size.width = scroll.contentSize.width
    }

    func focusBody() {
        window?.makeFirstResponder(textView)
        if kind == .todo, textView.string.isEmpty { textView.appendTask() }
        else { textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0)) }
    }

    func focusTitle() { window?.makeFirstResponder(titleField) }

    private func updatePin() {
        pinButton.image = symbol(pinned ? "pin.fill" : "pin")
        pinButton.contentTintColor = pinned ? accent : Theme.inkSoft
        pinButton.toolTip = pinned ? "Let it tuck away" : "Keep open"
    }

    private func updateCount() {
        let c = Checklist.counts(textView.string)
        countLabel.stringValue = c.total > 0 ? "\(c.done) of \(c.total) done" : ""
        glowing = Checklist.isDue(textView.string)
    }

    private func bodyChanged(_ s: String) {
        updateCount()
        onBody?(s)
    }

    func controlTextDidChange(_ obj: Notification) { onTitle?(titleField.stringValue) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) { focusBody(); return true }
        if sel == #selector(NSResponder.cancelOperation(_:)) { onEscape?(); return true }
        return false
    }

    @objc private func togglePin() { onPin?(!pinned) }
    @objc private func addTask() { textView.appendTask() }

    private func colorItems() -> [NSMenuItem] {
        Palette.names.enumerated().map { i, name in
            ActionItem(name, on: i == color, image: Icons.dot(Theme.note(i))) { [weak self] in self?.onColor?(i) }
        }
    }

    @objc private func showColors(_ sender: NSView) {
        let menu = NSMenu()
        colorItems().forEach { menu.addItem($0) }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 6), in: sender)
    }

    @objc private func showMore(_ sender: NSView) {
        let menu = NSMenu()
        menu.addItem(submenu("Color", colorItems()))
        menu.addItem(ActionItem("To-do List", on: kind == .todo) { [weak self] in
            guard let self else { return }
            self.onKind?(self.kind == .todo ? .note : .todo)
        })
        menu.addItem(.separator())
        menu.addItem(ActionItem("Add Task") { [weak self] in self?.textView.appendTask() })
        let time = ActionItem("Add Time to This Task") { [weak self] in self?.textView.addTimeToCurrentTask() }
        time.isEnabled = textView.caretIsOnTask
        menu.addItem(time)
        let done = Checklist.counts(textView.string).done
        let clear = ActionItem("Clear Done Tasks") { [weak self] in
            guard let self else { return }
            self.textView.replaceAll(Checklist.clearDone(self.textView.string))
        }
        clear.isEnabled = done > 0
        menu.autoenablesItems = false
        menu.addItem(clear)
        menu.addItem(.separator())
        menu.addItem(ActionItem("Move to Archive") { [weak self] in self?.onArchive?() })
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 6), in: sender)
    }
}

// MARK: - All tasks

final class TasksView: PaperView {
    private let header = NSTextField(labelWithString: "All tasks")
    private let summary = NSTextField(labelWithString: "")
    private let scroll = NSScrollView(frame: .zero)
    private let list = FlippedView(frame: .zero)
    private var showDoneButton: NSButton!
    private(set) var showDone = false
    private var rows: [(TaskRef, Note)] = []

    var onToggle: ((TaskRef) -> Void)?
    var onOpenNote: ((UUID) -> Void)?
    var onEscape: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        accent = Theme.ink
        header.font = Theme.titleFont
        header.textColor = Theme.ink
        summary.font = Theme.smallFont
        summary.textColor = Theme.inkSoft
        summary.alignment = .right
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = list
        showDoneButton = textButton("Show done", self, #selector(toggleDone))
        let views: [NSView] = [header, summary, scroll, showDoneButton]
        views.forEach { addSubview($0) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override func cancelOperation(_ sender: Any?) { onEscape?() }

    @objc private func toggleDone() {
        showDone.toggle()
        showDoneButton.attributedTitle = NSAttributedString(string: showDone ? "Hide done" : "Show done", attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: Theme.inkSoft])
        rebuild()
    }

    func load(_ tasks: [TaskRef], notes: [Note], edge: Edge, now: Date = Date()) {
        self.edge = edge
        let byID = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        var pairs = tasks.compactMap { t in byID[t.noteID].map { (t, $0) } }
        // Tasks with a time first, soonest first; the rest keep their order.
        let timed = pairs.filter { $0.0.task.due != nil }.sorted { $0.0.task.due! < $1.0.task.due! }
        pairs = timed + pairs.filter { $0.0.task.due == nil }
        rows = pairs
        let open = tasks.filter { !$0.task.done }.count
        let due = tasks.filter { !$0.task.done && ($0.task.due.map { $0 <= now } ?? false) }.count
        summary.stringValue = due > 0 ? "\(open) open, \(due) due" : "\(open) open"
        glowing = due > 0
        rebuild(now: now)
        needsLayout = true
    }

    private func rebuild(now: Date = Date()) {
        list.subviews.forEach { $0.removeFromSuperview() }
        let width = max(scroll.contentSize.width, 200)
        var y: CGFloat = 4
        let visible = rows.filter { showDone || !$0.0.task.done }
        if visible.isEmpty {
            let empty = NSTextField(wrappingLabelWithString: "No open tasks. Type [] and a space in any note to add one.")
            empty.font = Theme.bodyFont
            empty.textColor = Theme.inkSoft
            empty.frame = CGRect(x: 6, y: y + 6, width: width - 12, height: 40)
            list.addSubview(empty)
            y += 52
        }
        for (ref, note) in visible {
            let row = TaskRow(frame: CGRect(x: 0, y: y, width: width, height: 34))
            row.configure(ref, note: note, now: now)
            row.onToggle = { [weak self] in self?.onToggle?(ref) }
            row.onOpen = { [weak self] in self?.onOpenNote?(ref.noteID) }
            row.autoresizingMask = [.width]
            list.addSubview(row)
            y += 34
        }
        list.frame = CGRect(x: 0, y: 0, width: width, height: max(y + 4, scroll.contentSize.height))
    }

    override func layout() {
        super.layout()
        let r = inner
        header.frame = CGRect(x: r.minX, y: r.minY + 14, width: r.width - 110, height: 20)
        summary.frame = CGRect(x: r.maxX - 110, y: r.minY + 17, width: 110, height: 16)
        showDoneButton.frame = CGRect(x: r.minX - 2, y: r.maxY - 32, width: 90, height: 24)
        let oldWidth = scroll.contentSize.width
        scroll.frame = CGRect(x: r.minX - 6, y: r.minY + 44, width: r.width + 12, height: r.height - 44 - 36)
        if abs(scroll.contentSize.width - oldWidth) > 0.5 { rebuild() }
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class TaskRow: NSView {
    private let box = NSButton(frame: .zero)
    private let label = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let dot = NSImageView(frame: .zero)
    var onToggle: (() -> Void)?
    var onOpen: (() -> Void)?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        box.isBordered = false
        box.title = ""
        box.imagePosition = .imageOnly
        box.target = self
        box.action = #selector(toggle)
        label.lineBreakMode = .byTruncatingTail
        label.font = Theme.bodyFont
        detail.font = Theme.smallFont
        detail.alignment = .right
        detail.lineBreakMode = .byTruncatingTail
        let views: [NSView] = [box, label, detail, dot]
        views.forEach { addSubview($0) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(_ ref: TaskRef, note: Note, now: Date) {
        let t = ref.task
        let accent = Theme.note(note.color)
        box.image = symbol(t.done ? "checkmark.square.fill" : "square", 15, weight: .regular)
        box.contentTintColor = accent
        label.stringValue = t.text.isEmpty ? " " : t.text
        label.textColor = t.done ? Theme.inkSoft : Theme.ink
        if t.done {
            label.attributedStringValue = NSAttributedString(string: label.stringValue, attributes: [
                .font: Theme.bodyFont, .foregroundColor: Theme.inkSoft,
                .strikethroughStyle: NSUnderlineStyle.single.rawValue])
        }
        if let due = t.due {
            detail.stringValue = Checklist.describe(due, now: now)
            detail.textColor = !t.done && due <= now ? Theme.due : Theme.inkSoft
        } else {
            detail.stringValue = note.displayTitle
            detail.textColor = Theme.inkSoft
        }
        dot.image = Icons.dot(accent, size: 7)
        dot.toolTip = note.displayTitle
        label.toolTip = "Open \(note.displayTitle)"
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        box.frame = CGRect(x: 2, y: 7, width: 20, height: 20)
        dot.frame = CGRect(x: w - 13, y: 13, width: 7, height: 7)
        let detailWidth = min(120, ceil((detail.stringValue as NSString).size(withAttributes: [.font: Theme.smallFont]).width) + 4)
        detail.frame = CGRect(x: w - 20 - detailWidth, y: 9, width: detailWidth, height: 16)
        label.frame = CGRect(x: 28, y: 7, width: detail.frame.minX - 36, height: 19)
    }

    @objc private func toggle() { onToggle?() }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if p.x > 26 { onOpen?() } else { onToggle?() }
    }
}
