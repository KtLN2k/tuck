// Screenshots drawn off screen with the app's own views, the app icon, and the self-test.
//
//   tuck render --out shots      (tuck-light.png, tuck-dark.png, tuck-left.png, tuck-tasks.png, icon.png)
//   tuck icon --out Tuck.iconset
//   tuck selftest

import AppKit
import ImageIO
import UniformTypeIdentifiers

// MARK: - Screenshots

/// A made-up desktop: wallpaper, menu bar, and another app's window for the note to slide over.
final class DeskView: NSView {
    var dark = false
    var panelRect: CGRect?
    var panelRadius: CGFloat = 22

    override func draw(_ dirtyRect: NSRect) {
        let wall = dark ? [NSColor(hex: 0x1D2333), NSColor(hex: 0x2E2438)] : [NSColor(hex: 0xD6E2EC), NSColor(hex: 0xF4E3D3)]
        NSGradient(colors: wall)?.draw(in: bounds, angle: -55)

        // Someone else's window.
        let win = CGRect(x: bounds.width * 0.1, y: bounds.height * 0.12, width: bounds.width * 0.55, height: bounds.height * 0.68)
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow()
        sh.shadowBlurRadius = 30
        sh.shadowOffset = NSSize(width: 0, height: -12)
        sh.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.5 : 0.18)
        sh.set()
        NSColor(hex: dark ? 0x2B2B2E : 0xFFFFFF).setFill()
        NSBezierPath(roundedRect: win, xRadius: 12, yRadius: 12).fill()
        NSGraphicsContext.restoreGraphicsState()
        for (i, hex) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
            NSColor(hex: UInt32(hex)).setFill()
            NSBezierPath(ovalIn: CGRect(x: win.minX + 16 + CGFloat(i) * 20, y: win.maxY - 24, width: 12, height: 12)).fill()
        }
        let bar = NSColor(hex: dark ? 0x3A3A3E : 0xE9E9EC)
        bar.setFill()
        var y = win.maxY - 70
        for w in [0.62, 0.8, 0.7, 0.4, 0.75, 0.66, 0.5, 0.72, 0.58] {
            NSBezierPath(roundedRect: CGRect(x: win.minX + 36, y: y, width: (win.width - 72) * w, height: 12), xRadius: 6, yRadius: 6).fill()
            y -= 34
        }

        // Menu bar with the Tuck icon.
        let menuBar = CGRect(x: 0, y: bounds.height - 25, width: bounds.width, height: 25)
        (dark ? NSColor(hex: 0x14151B, alpha: 0.8) : NSColor(white: 1, alpha: 0.6)).setFill()
        menuBar.fill()
        let ink = dark ? NSColor(white: 1, alpha: 0.9) : NSColor(white: 0, alpha: 0.85)
        let icon = Icons.statusImage()
        let tinted = NSImage(size: icon.size, flipped: false) { r in
            icon.draw(in: r)
            ink.set()
            r.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: CGRect(x: bounds.width - 128, y: menuBar.minY + 3.5, width: 18, height: 18))
        ("Sun 10:41" as NSString).draw(at: CGPoint(x: bounds.width - 96, y: menuBar.minY + 4),
                                       withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: ink])

        // The panel's shadow (a real window gets it from macOS).
        if let r = panelRect {
            NSGraphicsContext.saveGraphicsState()
            let s = NSShadow()
            s.shadowBlurRadius = 26
            s.shadowOffset = NSSize(width: 0, height: -10)
            s.shadowColor = NSColor.black.withAlphaComponent(dark ? 0.55 : 0.22)
            s.set()
            NSColor(hex: 0x111113).setFill()
            NSBezierPath(roundedRect: r, xRadius: panelRadius, yRadius: panelRadius).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

struct Scene {
    var name: String
    var edge: Edge
    var dark: Bool
    var peek: Bool
    var open: Int?        // chip index; 0 is All tasks
    var zoom: CGRect? = nil   // crop the picture to this part of the screen
}

func writePNG(_ rep: NSBitmapImageRep, to url: URL) -> Bool {
    guard let data = rep.representation(using: .png, properties: [:]) else { return false }
    return (try? data.write(to: url)) != nil
}

func render(_ scene: Scene, notes: [Note], to url: URL) -> Bool {
    let size = CGSize(width: 1440, height: 900)
    let area = CGRect(x: 0, y: 0, width: size.width, height: size.height - 25)
    let now = Date()
    let tasks = notes.flatMap { n in Checklist.tasks(in: n.body, now: now).map { TaskRef(noteID: n.id, task: $0) } }
    var items = [TabItem(kind: .tasks, title: "All tasks", color: Theme.tasksColor,
                         badge: "\(tasks.filter { !$0.task.done }.count)",
                         glowing: tasks.contains { !$0.task.done && ($0.task.due.map { $0 <= now } ?? false) })]
    for n in notes {
        items.append(TabItem(kind: .note(n.id), title: n.displayTitle, color: n.color, glowing: Checklist.isDue(n.body, now: now)))
    }
    items.append(TabItem(kind: .add, title: "New note", color: Theme.tasksColor))
    let g = DockGeometry(edge: scene.edge, area: area)

    let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
    let dark = NSAppearance(named: .darkAqua)!
    window.appearance = dark
    let desk = DeskView(frame: CGRect(origin: .zero, size: size))
    desk.dark = scene.dark
    window.contentView = desk

    let handle = HandleView(frame: g.handleFrame(peek: scene.peek || scene.open != nil))
    handle.edge = scene.edge
    handle.dots = notes.map { ($0.color, Checklist.isDue($0.body, now: now)) }
    desk.addSubview(handle)

    if let i = scene.open {
        let frame = g.panelFrame()
        desk.panelRect = frame
        let shell = ShellView(frame: frame)
        desk.addSubview(shell)
        let pageSize = CGSize(width: frame.width, height: frame.height - DockGeometry.pageTop)
        if i == 0 {
            let v = TasksView(frame: CGRect(origin: .zero, size: pageSize))
            shell.page = v
            v.load(tasks, notes: notes, edge: scene.edge, now: now)
        } else {
            let v = NoteView(frame: CGRect(origin: .zero, size: pageSize))
            shell.page = v
            v.load(notes[i - 1], edge: scene.edge)
        }
        shell.chips.load(items, selected: items[i].kind)
    }

    var ok = false
    dark.performAsCurrentDrawingAppearance {
        desk.layoutSubtreeIfNeeded()
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        desk.cacheDisplay(in: desk.bounds, to: rep)
        guard let zoom = scene.zoom else { ok = writePNG(rep, to: url); return }
        // Crop (zoom is in screen points, y up; the image is y down, at 2x).
        let px = CGRect(x: zoom.minX * 2, y: (size.height - zoom.maxY) * 2, width: zoom.width * 2, height: zoom.height * 2)
        guard let cg = rep.cgImage?.cropping(to: px) else { return }
        ok = writePNG(NSBitmapImageRep(cgImage: cg), to: url)
    }
    return ok
}

func runRender(_ args: [String]) -> Int32 {
    _ = NSApplication.shared
    var out = "shots"
    if let i = args.firstIndex(of: "--out"), i + 1 < args.count { out = args[i + 1] }
    let dir = URL(fileURLWithPath: out, isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let notes = Samples.notes()
    let area = CGRect(x: 0, y: 0, width: 1440, height: 875)
    let handle = DockGeometry(edge: .right, area: area).handleFrame(peek: true)
    let scenes = [
        Scene(name: "tuck-note", edge: .right, dark: false, peek: true, open: 1),
        Scene(name: "tuck-tasks", edge: .right, dark: true, peek: true, open: 0),
        Scene(name: "tuck-closed", edge: .right, dark: false, peek: false, open: nil),
        Scene(name: "tuck-handle", edge: .right, dark: false, peek: true, open: nil,
              zoom: CGRect(x: area.maxX - 240, y: handle.midY - 90, width: 240, height: 180)),
        Scene(name: "tuck-left", edge: .left, dark: true, peek: true, open: 3),
    ]
    var failed = false
    for s in scenes {
        let url = dir.appendingPathComponent(s.name + ".png")
        if render(s, notes: notes, to: url) { print("wrote \(url.path)") } else { print("could not draw \(s.name)"); failed = true }
    }
    let icon = drawBitmap(pixels: 1024, points: 512) { drawAppIcon(512) }
    if !writePNG(icon, to: dir.appendingPathComponent("icon.png")) { failed = true }
    if writeOpeningGIF(notes: notes, to: dir.appendingPathComponent("tuck-opening.gif")) { print("wrote tuck-opening.gif") }
    else { print("could not draw the opening"); failed = true }
    return failed ? 1 : 0
}

// MARK: - The opening, as a GIF

/// One frame: the handle at `handleFrame`, and the panel at `shellFrame` with its
/// contents faded in by `content` (0...1).
func drawFrame(notes: [Note], open index: Int, edge: Edge, handleFrame: CGRect, shellFrame: CGRect?,
               content: CGFloat, crop: CGRect) -> CGImage? {
    let size = CGSize(width: 1440, height: 900)
    let area = CGRect(x: 0, y: 0, width: size.width, height: size.height - 25)
    let now = Date()
    let g = DockGeometry(edge: edge, area: area)
    func picture(withContent: Bool) -> CGImage? {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        let dark = NSAppearance(named: .darkAqua)!
        window.appearance = dark
        let desk = DeskView(frame: CGRect(origin: .zero, size: size))
        window.contentView = desk
        let handle = HandleView(frame: handleFrame)
        handle.edge = edge
        handle.dots = notes.map { ($0.color, Checklist.isDue($0.body, now: now)) }
        desk.addSubview(handle)
        if let f = shellFrame {
            desk.panelRect = f
            desk.panelRadius = min(22, f.width / 2, f.height / 2)
            let shell = ShellView(frame: f)
            desk.addSubview(shell)
            shell.container.isHidden = !withContent
            let v = NoteView(frame: CGRect(x: 0, y: 0, width: DockGeometry.panelSize.width,
                                           height: DockGeometry.panelSize.height - DockGeometry.pageTop))
            shell.page = v
            v.load(notes[index], edge: edge)
            var items = [TabItem(kind: .tasks, title: "All tasks", color: Theme.tasksColor, badge: "11")]
            items += notes.map { TabItem(kind: .note($0.id), title: $0.displayTitle, color: $0.color, glowing: Checklist.isDue($0.body, now: now)) }
            items.append(TabItem(kind: .add, title: "", color: 0))
            shell.chips.load(items, selected: .note(notes[index].id))
        }
        var image: CGImage?
        dark.performAsCurrentDrawingAppearance {
            desk.layoutSubtreeIfNeeded()
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
            rep.size = size
            desk.cacheDisplay(in: desk.bounds, to: rep)
            image = rep.cgImage?.cropping(to: CGRect(x: crop.minX, y: size.height - crop.maxY, width: crop.width, height: crop.height))
        }
        return image
    }
    _ = g
    guard let base = picture(withContent: false) else { return nil }
    guard content > 0, shellFrame != nil, let full = picture(withContent: true) else { return base }
    let w = base.width, h = base.height
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return base }
    let r = CGRect(x: 0, y: 0, width: w, height: h)
    ctx.draw(base, in: r)
    ctx.setAlpha(min(1, content))
    ctx.draw(full, in: r)
    return ctx.makeImage()
}

/// The same curve the app animates with (a CSS-style cubic bezier).
func ease(_ x: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) -> CGFloat {
    func bez(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { 3 * a * t * (1 - t) * (1 - t) + 3 * b * t * t * (1 - t) + t * t * t }
    var lo: CGFloat = 0, hi: CGFloat = 1
    for _ in 0..<30 { let mid = (lo + hi) / 2; if bez(mid, x1, x2) < x { lo = mid } else { hi = mid } }
    return bez((lo + hi) / 2, y1, y2)
}

func mix(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
    CGRect(x: a.minX + (b.minX - a.minX) * t, y: a.minY + (b.minY - a.minY) * t,
           width: a.width + (b.width - a.width) * t, height: a.height + (b.height - a.height) * t).integral
}

func writeOpeningGIF(notes: [Note], to url: URL) -> Bool {
    let area = CGRect(x: 0, y: 0, width: 1440, height: 875)
    let g = DockGeometry(edge: .right, area: area)
    let rest = g.handleFrame(peek: false), peek = g.handleFrame(peek: true), panel = g.panelFrame()
    let crop = CGRect(x: 1440 - 460, y: panel.minY - 50, width: 460, height: panel.height + 100)
    var frames: [(CGRect, CGRect?, CGFloat, Double)] = []   // handle, panel, content, seconds
    frames.append((rest, nil, 0, 0.9))
    for i in 1...5 { frames.append((mix(rest, peek, ease(CGFloat(i) / 5, 0.2, 0.9, 0.3, 1)), nil, 0, 1.0 / 30)) }
    frames.append((peek, nil, 0, 0.25))
    for i in 0...10 {   // 0.34 s grow, contents fading in from 0.12 s for 0.22 s
        let t = CGFloat(i) / 10, time = 0.34 * t
        frames.append((peek, mix(peek, panel, ease(t, 0.16, 1, 0.3, 1)), max(0, min(1, (time - 0.12) / 0.22)), 0.034))
    }
    frames.append((peek, panel, 1, 2.2))
    for i in 0...3 { frames.append((peek, panel, 1 - CGFloat(i) / 3, 0.033)) }
    for i in 1...8 { frames.append((peek, mix(panel, rest, ease(CGFloat(i) / 8, 0.4, 0, 0.2, 1)), 0, 0.033)) }
    for i in 1...4 { frames.append((mix(peek, rest, CGFloat(i) / 4), nil, 0, 0.033)) }

    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else { return false }
    CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
    for (h, p, c, d) in frames {
        guard let img = drawFrame(notes: notes, open: 0, edge: .right, handleFrame: h, shellFrame: p, content: c, crop: crop) else { return false }
        CGImageDestinationAddImage(dest, img, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: d]] as CFDictionary)
    }
    return CGImageDestinationFinalize(dest)
}

// MARK: - App icon

func drawBitmap(pixels: Int, points: CGFloat, _ draw: () -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: points, height: points)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

/// A warm square with two tabs on its right edge and a note sliding out.
func drawAppIcon(_ s: CGFloat) {
    let body = CGRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    let tile = NSBezierPath(roundedRect: body, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = s * 0.03
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.set()
    NSColor(hex: 0xF4ECDD).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(hex: 0xFFF9EF), ending: NSColor(hex: 0xEEDFC6))?.draw(in: tile, angle: -90)

    NSGraphicsContext.saveGraphicsState()
    tile.addClip()
    let tabs: [(UInt32, CGFloat, CGFloat)] = [(0xE07A5F, 0.64, 0.12), (0xE3A93B, 0.50, 0.10), (0x5B9BD5, 0.29, 0.17)]
    for (hex, y, h) in tabs {
        NSColor(hex: hex).setFill()
        NSBezierPath(roundedRect: CGRect(x: s * 0.83, y: s * y, width: s * 0.12, height: s * h), xRadius: s * 0.025, yRadius: s * 0.025).fill()
    }
    NSGraphicsContext.restoreGraphicsState()

    let card = CGRect(x: s * 0.24, y: s * 0.22, width: s * 0.55, height: s * 0.46)
    let cardPath = NSBezierPath(roundedRect: card, xRadius: s * 0.05, yRadius: s * 0.05)
    NSGraphicsContext.saveGraphicsState()
    let cs = NSShadow()
    cs.shadowBlurRadius = s * 0.035
    cs.shadowOffset = NSSize(width: 0, height: -s * 0.015)
    cs.shadowColor = NSColor.black.withAlphaComponent(0.22)
    cs.set()
    NSColor.white.setFill()
    cardPath.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    cardPath.addClip()
    NSColor(hex: 0x5B9BD5).setFill()
    NSBezierPath(rect: CGRect(x: card.maxX - s * 0.035, y: card.minY, width: s * 0.035, height: card.height)).fill()
    NSGraphicsContext.restoreGraphicsState()

    let ink = NSColor(hex: 0x3A3833)
    for (i, w) in [0.26, 0.2, 0.3].enumerated() {
        let y = card.maxY - s * (0.11 + CGFloat(i) * 0.11)
        let box = CGRect(x: card.minX + s * 0.06, y: y - s * 0.02, width: s * 0.055, height: s * 0.055)
        let boxPath = NSBezierPath(roundedRect: box, xRadius: s * 0.012, yRadius: s * 0.012)
        boxPath.lineWidth = s * 0.012
        ink.withAlphaComponent(0.75).setStroke()
        boxPath.stroke()
        if i == 0 {
            let tick = NSBezierPath()
            tick.move(to: CGPoint(x: box.minX + box.width * 0.2, y: box.midY))
            tick.line(to: CGPoint(x: box.minX + box.width * 0.45, y: box.minY + box.height * 0.22))
            tick.line(to: CGPoint(x: box.maxX + box.width * 0.15, y: box.maxY + box.height * 0.1))
            tick.lineWidth = s * 0.016
            tick.lineCapStyle = .round
            NSColor(hex: 0xE07A5F).setStroke()
            tick.stroke()
        }
        ink.withAlphaComponent(i == 0 ? 0.3 : 0.6).setFill()
        NSBezierPath(roundedRect: CGRect(x: box.maxX + s * 0.04, y: box.midY - s * 0.012, width: s * CGFloat(w), height: s * 0.024),
                     xRadius: s * 0.012, yRadius: s * 0.012).fill()
    }
}

func runIcon(_ args: [String]) -> Int32 {
    var out = "Tuck.iconset"
    if let i = args.firstIndex(of: "--out"), i + 1 < args.count { out = args[i + 1] }
    let dir = URL(fileURLWithPath: out, isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for size in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let name = scale == 1 ? "icon_\(size)x\(size).png" : "icon_\(size)x\(size)@2x.png"
            let rep = drawBitmap(pixels: size * scale, points: CGFloat(size)) { drawAppIcon(CGFloat(size)) }
            guard writePNG(rep, to: dir.appendingPathComponent(name)) else { return 1 }
        }
    }
    return 0
}

// MARK: - Self-test

func runSelfTest() -> Int32 {
    var failures: [String] = []
    var count = 0
    func check(_ ok: Bool, _ name: String) {
        count += 1
        if !ok { failures.append(name) }
    }
    let o = Checklist.open, d = Checklist.done

    // Tasks in text
    check(Checklist.normalize("[] a\n[ ] b\n[x] c\nplain") == "\(o) a\n\(o) b\n\(d) c\nplain", "markers become boxes")
    check(Checklist.toggled("\(o) milk") == "\(d) milk", "tick a task")
    check(Checklist.toggled("\(d) milk") == "\(o) milk", "untick a task")
    check(Checklist.clearDone("\(o) a\n\(d) b\nc") == "\(o) a\nc", "clear done tasks")
    let counts = Checklist.counts("\(o) a\n\(d) b\n\(d) c\nnote")
    check(counts.done == 2 && counts.total == 3, "count tasks")
    check(Checklist.toggleTask(in: "x\n\(o) a\n\(o) b", line: 2) == "x\n\(o) a\n\(d) b", "toggle a task by line")
    check(Checklist.toggleTask(in: "x", line: 7) == "x", "toggle a missing line does nothing")

    // Times
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
    let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 16, minute: 30))!
    func at(_ y: Int, _ m: Int, _ day: Int, _ h: Int, _ min: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h, minute: min))!
    }
    let (rest, due) = Checklist.splitDue("Call the bank @15:00", now: now, calendar: cal)
    check(rest == "Call the bank" && due == at(2026, 12, 27, 15, 0), "a bare time is today")
    check(Checklist.splitDue("Pay rent @31/12 9:30", now: now, calendar: cal).1 == at(2026, 12, 31, 9, 30), "day/month and time")
    check(Checklist.splitDue("Dentist @2027-01-04 8:15", now: now, calendar: cal).1 == at(2027, 1, 4, 8, 15), "full date and time")
    check(Checklist.splitDue("Renew @3/1", now: now, calendar: cal).1 == at(2027, 1, 3, 9, 0), "early next year, 9:00 by default")
    check(Checklist.splitDue("Mail ben@example.com", now: now, calendar: cal).1 == nil, "an email address is not a time")
    check(Checklist.splitDue("Meet @25:00", now: now, calendar: cal).1 == nil, "a bad hour is not a time")
    check(Checklist.splitDue("Party @31/2", now: now, calendar: cal).1 == nil, "a bad date is not a time")
    check(Checklist.expandTimes("\(o) Call @18:00", now: now, calendar: cal) == "\(o) Call @27/12 18:00", "a later time stays today")
    check(Checklist.expandTimes("\(o) Call @9:05", now: now, calendar: cal) == "\(o) Call @28/12 9:05", "an earlier time means tomorrow")
    check(Checklist.expandTimes("Plain @9:05", now: now, calendar: cal) == "Plain @9:05", "only tasks get dates")
    check(Checklist.isDue("\(o) Call @27/12 15:00", now: now, calendar: cal), "a past time is due")
    check(!Checklist.isDue("\(d) Call @27/12 15:00", now: now, calendar: cal), "a ticked task is not due")
    check(!Checklist.isDue("\(o) Call @27/12 18:00", now: now, calendar: cal), "a later time is not due yet")
    check(Checklist.describe(at(2026, 12, 28, 9, 0), now: now, calendar: cal) == "Tomorrow 9:00", "describe tomorrow")
    let tasks = Checklist.tasks(in: "note\n\(o) a @27/12 15:00\n\(d) b", now: now, calendar: cal)
    check(tasks.count == 2 && tasks[0].line == 1 && tasks[0].text == "a" && tasks[0].due != nil && tasks[1].done, "list tasks")

    // Notes
    check(Note(title: "", body: "\n\(o) Buy milk\nmore").displayTitle == "Buy milk", "title from the first line")
    check(Note().displayTitle == "Untitled", "empty note title")
    check(Note(title: "  Plan  ").displayTitle == "Plan", "title trimmed")

    // Saving
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tuck-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let a = Store(dir: dir)
    check(a.isNew, "first launch has no file")
    let n = a.add(title: "שלום", body: "\(o) task", kind: .todo)
    a.update(n.id) { $0.body += "\nmore" }
    a.updateSettings { $0.edge = .left }
    a.saveNow()
    let b = Store(dir: dir)
    check(!b.isNew && b.notes.count == 1, "notes load back")
    check(b.notes.first?.title == "שלום" && b.notes.first?.body == "\(o) task\nmore" && b.notes.first?.kind == .todo, "note content survives")
    check(b.settings.edge == .left, "settings survive")
    let attrs = try? FileManager.default.attributesOfItem(atPath: b.file.path)
    let perms = (attrs?[.posixPermissions] as? NSNumber)?.intValue
    check(perms == 0o600, "notes file is private to the user")
    b.update(n.id) { $0.archived = true }
    check(b.notes.isEmpty && b.archived.count == 1, "archive hides a note")

    let old = dir.appendingPathComponent("old")
    try? FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try? #"{"version":1,"notes":[{"title":"Old","body":"x","shape":"round"}]}"#.data(using: .utf8)!.write(to: old.appendingPathComponent("notes.json"))
    let c = Store(dir: old)
    check(c.notes.count == 1 && c.notes[0].title == "Old" && c.settings.edge == .right, "older and newer files still load")

    let bad = dir.appendingPathComponent("bad")
    try? FileManager.default.createDirectory(at: bad, withIntermediateDirectories: true)
    try? "not json".data(using: .utf8)!.write(to: bad.appendingPathComponent("notes.json"))
    let e = Store(dir: bad)
    let kept = (try? FileManager.default.contentsOfDirectory(atPath: bad.path))?.contains { $0.hasPrefix("notes-unreadable-") } ?? false
    check(e.notes.isEmpty && kept, "an unreadable file is kept, not overwritten")

    // Layout
    for area in [CGRect(x: 0, y: 0, width: 1512, height: 944), CGRect(x: 1512, y: 80, width: 1920, height: 1055),
                 CGRect(x: 0, y: 0, width: 1024, height: 640)] {
        for edge in Edge.allCases {
            let g = DockGeometry(edge: edge, area: area)
            for peek in [false, true] {
                check(area.insetBy(dx: -0.5, dy: -0.5).contains(g.handleFrame(peek: peek)), "handle on screen: \(edge) \(peek)")
            }
            let rest = g.handleFrame(peek: false), out = g.handleFrame(peek: true)
            check(out.contains(CGPoint(x: rest.midX, y: rest.midY)), "the handle peeks out from where it rests: \(edge)")
            check(g.hitFrame().contains(CGPoint(x: out.midX, y: out.midY)), "the pointer finds the handle: \(edge)")
            let panel = g.panelFrame()
            check(area.contains(panel), "panel on screen: \(edge) \(area.size)")
            check(!panel.intersects(out), "panel beside the handle: \(edge)")
            let near = edge.isVertical ? abs((edge == .right ? area.maxX - panel.maxX : panel.minX - area.minX))
                                       : abs((edge == .top ? area.maxY - panel.maxY : panel.minY - area.minY))
            check(near < 40, "panel close to its edge: \(edge)")
        }
    }

    if failures.isEmpty {
        print("selftest: all \(count) checks passed")
        return 0
    }
    failures.forEach { print("FAIL: \($0)") }
    print("selftest: \(failures.count) of \(count) checks failed")
    return 1
}
