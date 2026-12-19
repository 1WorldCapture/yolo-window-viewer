import AppKit

enum MarkStyle: CaseIterable {
    case boxes, number, label

    var title: Phrase {
        switch self {
        case .boxes: .boxes
        case .number: .numbers
        case .label: .scores
        }
    }
}

final class MarkPanel: NSPanel {
    let marks = MarkView()
    override var canBecomeKey: Bool { marks.selecting }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        contentView = marks
        backgroundColor = .clear
        isOpaque = false
        isReleasedWhenClosed = false
        hasShadow = false
        hidesOnDeactivate = false
        level = .floating
        ignoresMouseEvents = true
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    func position(_ target: Target, covered: [CGRect]) {
        guard let height = NSScreen.screens.first?.frame.height else { return }
        let rect = target.panelFrame(primaryHeight: height)
        if frame != rect { setFrame(rect, display: true) }
        if covered != marks.covered {
            marks.covered = covered
            marks.needsDisplay = true
        }
    }

    func select(_ callback: ((CGRect?) -> Void)?) {
        marks.completion = callback
        ignoresMouseEvents = callback == nil
        marks.anchor = nil
        marks.drag = nil
        marks.needsDisplay = true
        marks.window?.invalidateCursorRects(for: marks)
        if callback != nil {
            makeKeyAndOrderFront(nil)
            makeFirstResponder(marks)
        } else {
            orderOut(nil)
        }
    }
}

final class MarkView: NSView {
    var clearsBackground = true
    var items: [(Int, Detection)] = []
    var style = MarkStyle.label
    var iconName: String?
    var region = CGRect.unit
    var covered = [CGRect]()
    var focus: Int?
    var completion: ((CGRect?) -> Void)?
    var anchor: CGPoint?
    var drag: CGRect?
    var selecting: Bool { completion != nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { selecting }

    override func resetCursorRects() {
        if selecting { addCursorRect(bounds, cursor: .crosshair) }
    }

    override func mouseDown(with event: NSEvent) {
        anchor = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let anchor else { return }
        let end = convert(event.locationInWindow, from: nil)
        drag = CGRect(x: anchor.x, y: anchor.y, width: end.x - anchor.x,
                      height: end.y - anchor.y).standardized.intersection(bounds)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        guard let drag, drag.width >= 12, drag.height >= 12 else { completion?(nil); return }
        completion?(drag.scaled(to: CGSize(width: 1 / bounds.width, height: 1 / bounds.height)))
    }

    override func cancelOperation(_ sender: Any?) { completion?(nil) }
    override func rightMouseDown(with event: NSEvent) { completion?(nil) }

    override func draw(_ dirtyRect: CGRect) {
        if clearsBackground {
            NSColor.clear.setFill()
            dirtyRect.fill(using: .copy)
        }
        if selecting {
            NSColor.black.withAlphaComponent(0.32).setFill()
            bounds.fill()
            if let drag {
                NSColor.clear.setFill()
                drag.fill(using: .copy)
                NSColor.cyan.setStroke()
                NSBezierPath(rect: drag).stroke()
            }
            return
        }
        let area = region.scaled(to: bounds.size)
        var labels: [CGRect] = []
        for (index, item) in items where focus == nil || focus == index {
            let box = item.rect.inside(area)
            guard box.width > 2, box.height > 2 else { continue }
            let palette: [NSColor] = [.systemTeal, .systemOrange, .systemPink, .systemBlue, .systemGreen, .systemPurple]
            let key = item.label.utf8.reduce(0) { $0 + Int($1) }
            let color = focus == index ? NSColor.yellow : palette[key % palette.count]
            let path = NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3)
            NSColor.black.withAlphaComponent(0.55).setStroke()
            path.lineWidth = 3.5
            path.stroke()
            color.setStroke()
            path.lineWidth = 2
            path.stroke()
            guard style != .boxes else { continue }
            let number = "\(index + 1)"
            let text = style == .number ? number : "\(number)  \(item.title(iconName: iconName).prefix(42))  \(item.percent)"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            var candidate: CGRect?
            for caption in [text, number] {
                let width = ceil(caption.size(withAttributes: attrs).width) + 10
                for y in [box.minY - 18, box.maxY, box.minY, box.maxY - 18] {
                    let rect = CGRect(x: max(0, min(box.minX, bounds.maxX - width)),
                                      y: max(0, min(y, bounds.maxY - 18)), width: width, height: 18)
                    if !labels.contains(where: { $0.intersects(rect) }) { candidate = rect; break }
                }
                guard let rect = candidate else { continue }
                labels.append(rect)
                NSColor(calibratedWhite: 0.08, alpha: 0.9).setFill()
                let chip = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
                chip.fill()
                color.setStroke()
                chip.stroke()
                caption.draw(at: CGPoint(x: rect.minX + 5, y: rect.minY + 2), withAttributes: attrs)
                break
            }
        }
        NSColor.clear.setFill()
        for rect in covered { rect.fill(using: .copy) }
    }
}
