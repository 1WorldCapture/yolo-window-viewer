import AppKit
import ScreenCaptureKit

struct LensError: LocalizedError {
    let message: Phrase
    var errorDescription: String? { message.english }

    init(_ message: Phrase) { self.message = message }
    init(_ detail: String) { self.init(Phrase(detail, detail)) }
    static let changed = LensError(.windowLost)
}

struct Target: Identifiable, Hashable {
    let id: CGWindowID
    let pid: pid_t
    let name: String
    let frame: CGRect

    static func list(includingViewer: Bool = false) -> [Target] {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                        kCGNullWindowID) as? [[String: Any]] else { return [] }
        return windows.compactMap { row in
            guard row[kCGWindowLayer as String] as? Int == 0,
                  let id = row[kCGWindowNumber as String] as? CGWindowID,
                  let pid = row[kCGWindowOwnerPID as String] as? pid_t,
                  includingViewer || pid != getpid(), let owner = row[kCGWindowOwnerName as String] as? String,
                  let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width >= 50, frame.height >= 36,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            let title = row[kCGWindowName as String] as? String ?? ""
            let name = title.isEmpty || title == owner ? owner : "\(owner) · \(title)"
            return Target(id: id, pid: pid, name: name, frame: frame)
        }
    }

    func matches(_ other: Target) -> Bool { id == other.id && pid == other.pid }

    // Quartz and AppKit have opposite Y axes, both relative to the primary screen.
    func panelFrame(primaryHeight: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
    }

    func visibleArea(in stack: [Target]) -> (Target, [CGRect])? {
        guard let index = stack.firstIndex(where: matches), stack[index].frame.size == frame.size
        else { return nil }
        let current = stack[index]
        let covered = stack.prefix(index).compactMap { other -> CGRect? in
            let overlap = current.frame.intersection(other.frame)
            return overlap.isNull ? nil : overlap.offsetBy(dx: -current.frame.minX, dy: -current.frame.minY)
        }
        return (current, covered)
    }
}

struct Snapshot {
    let target: Target
    let image: CGImage

    static func source(_ selection: Target) async throws -> (Target, SCContentFilter, SCStreamConfiguration) {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw LensError(.permission)
        }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: {
            $0.windowID == selection.id && $0.owningApplication?.processID == selection.pid
        }), let target = Target.list(includingViewer: selection.pid == getpid()).first(where: selection.matches),
           target.frame.size == window.frame.size else { throw LensError.changed }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        config.captureResolution = .best
        config.width = Int((window.frame.width * CGFloat(filter.pointPixelScale)).rounded())
        config.height = Int((window.frame.height * CGFloat(filter.pointPixelScale)).rounded())
        return (target, filter, config)
    }

    static func capture(_ selection: Target) async throws -> Snapshot {
        let (target, filter, config) = try await source(selection)
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard target.visibleArea(in: Target.list(includingViewer: target.pid == getpid())) != nil else { throw LensError.changed }
        return Snapshot(target: target, image: image)
    }

    func png(region: CGRect) throws -> Data {
        let pixels = region.scaled(to: CGSize(width: image.width, height: image.height)).integral
        guard let crop = image.cropping(to: pixels),
              let data = NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:])
        else { throw LensError(.cropFailed) }
        return data
    }
}

extension CGRect {
    static let unit = CGRect(x: 0, y: 0, width: 1, height: 1)

    func scaled(to size: CGSize) -> CGRect {
        applying(CGAffineTransform(scaleX: size.width, y: size.height))
    }

    func inside(_ region: CGRect) -> CGRect {
        scaled(to: region.size).offsetBy(dx: region.minX, dy: region.minY)
    }
}
