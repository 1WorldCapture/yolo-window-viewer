import AppKit
import XCTest
@testable import WindowLens

final class CaptureTests: XCTestCase {
    @MainActor
    func testOwnWindowCaptureAndMovement() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["WINDOWLENS_CAPTURE_TEST"] == "1")
        try XCTSkipUnless(CGPreflightScreenCaptureAccess(), "当前测试进程没有屏幕录制权限")
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 150, y: 250, width: 320, height: 200),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .systemBlue
        let block = NSView(frame: CGRect(x: 0, y: 100, width: 160, height: 100))
        block.wantsLayer = true
        block.layer?.backgroundColor = NSColor.red.cgColor
        window.contentView?.addSubview(block)
        window.orderFrontRegardless()
        let overlay = MarkPanel()
        defer { overlay.orderOut(nil); window.close() }
        try await Task.sleep(for: .milliseconds(350))
        let target = try XCTUnwrap(Target.list(includingViewer: true).first {
            $0.id == CGWindowID(window.windowNumber) && $0.pid == getpid()
        })
        let snap = try await Snapshot.capture(target)
        XCTAssertEqual(snap.image.width * 200, snap.image.height * 320)
        let data = try snap.png(region: CGRect(x: 0, y: 0, width: 0.5, height: 0.5))
        let crop = try XCTUnwrap(NSBitmapImageRep(data: data))
        XCTAssertEqual(crop.pixelsWide, snap.image.width / 2)
        let pixel = try XCTUnwrap(crop.colorAt(x: 10, y: 10)?.usingColorSpace(.sRGB))
        XCTAssertGreaterThan(pixel.redComponent, 0.8)
        XCTAssertLessThan(pixel.blueComponent, 0.2)
        overlay.position(target, covered: [])
        overlay.orderFrontRegardless()
        XCTAssertTrue(overlay.ignoresMouseEvents)
        XCTAssertEqual(overlay.frame, window.frame)
        window.setFrameOrigin(CGPoint(x: 260, y: 310))
        try await Task.sleep(for: .milliseconds(200))
        let current = try XCTUnwrap(target.visibleArea(in: Target.list(includingViewer: true)))
        overlay.position(current.0, covered: current.1)
        XCTAssertEqual(overlay.frame, window.frame)
        window.setContentSize(CGSize(width: 480, height: 200))
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(target.visibleArea(in: Target.list(includingViewer: true)))
    }
}
