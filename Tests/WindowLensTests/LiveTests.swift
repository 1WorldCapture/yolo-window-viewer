import AppKit
import XCTest
@testable import WindowLens

final class LiveTests: XCTestCase {
    func testOnlyChangesInsideSelectionEmitFrames() throws {
        var source: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, 80, 50, kCVPixelFormatType_32BGRA, nil, &source), kCVReturnSuccess)
        let buffer = try XCTUnwrap(source)
        let region = CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        var filter = FrameFilter()
        func change(_ x: Int, _ y: Int) throws {
            CVPixelBufferLockBaseAddress(buffer, [])
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer))
            let offset = y * CVPixelBufferGetBytesPerRow(buffer) + x * 4
            bytes.assumingMemoryBound(to: UInt8.self)[offset] ^= 255
        }
        XCTAssertNotNil(try filter.image(buffer, region: region))
        XCTAssertNil(try filter.image(buffer, region: region))
        try change(39, 0)
        try change(75, 25)
        XCTAssertNil(try filter.image(buffer, region: region))
        try change(40, 24)
        XCTAssertNotNil(try filter.image(buffer, region: region))
        XCTAssertNil(try filter.image(buffer, region: region))
    }

    @MainActor
    private func waitFor(_ session: Session, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(60))
        while !condition() {
            if let error = session.failure { throw LensError(error) }
            guard .now < deadline else { throw LensError("等待超时 · \(session.status)") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    @MainActor
    func testLiveWindowWithOmniParser() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["WINDOWLENS_LIVE_TEST"] == "1")
        try XCTSkipUnless(CGPreflightScreenCaptureAccess(), "当前测试进程没有屏幕录制权限")
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 140, y: 240, width: 540, height: 300),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .white
        let search = NSSearchField(frame: CGRect(x: 40, y: 245, width: 460, height: 30))
        search.placeholderString = "搜索文件"
        window.contentView?.addSubview(search)
        for i in 0..<3 {
            let button = NSButton(title: ["添加", "打开", "保存"][i], target: nil, action: nil)
            button.frame = CGRect(x: 40 + 150 * i, y: 60, width: 120, height: 35)
            window.contentView?.addSubview(button)
        }
        let session = Session(defaults: nil)
        defer { session.shutdown(); window.close() }
        session.model = "omni"
        session.limit = 8
        window.orderFrontRegardless()
        try await Task.sleep(for: .milliseconds(250))
        let target = try XCTUnwrap(Target.list(includingViewer: true).first {
            $0.id == CGWindowID(window.windowNumber) && $0.pid == getpid()
        })
        session.choose(target)
        session.setLive(true)
        try await waitFor(session) { !session.busy && session.snapshot != nil }
        XCTAssertTrue(session.live)
        XCTAssertTrue(session.overlay.isVisible)
        XCTAssertFalse(session.items.isEmpty)
        XCTAssertNotNil(session.items.first?.caption)
        let original = try XCTUnwrap(session.snapshot?.image)
        let caption = session.items.first?.caption
        session.language = .chinese
        XCTAssertTrue(session.live)
        XCTAssertTrue(session.overlay.isVisible)
        XCTAssertEqual(session.overlay.marks.iconName, "图标")
        XCTAssertTrue(session.status.contains("个候选"))
        XCTAssertEqual(session.items.first?.caption, caption)
        session.language = .english
        XCTAssertEqual(session.overlay.marks.iconName, "Icon")
        XCTAssertTrue(session.status.contains("candidate"))
        try await Task.sleep(for: .milliseconds(750))
        XCTAssertTrue(original === session.snapshot?.image)
        window.contentView?.subviews.forEach { $0.removeFromSuperview() }
        try await waitFor(session) { session.snapshot?.image !== original && !session.busy }
        // Uniform backgrounds can produce weak candidates below the display threshold.
        XCTAssertTrue(session.filtered.isEmpty)
        XCTAssertTrue(session.overlay.marks.items.isEmpty)
        XCTAssertFalse(session.overlay.isVisible)
        window.setContentSize(CGSize(width: 500, height: 320))
        try await waitFor(session) { session.snapshot?.target.frame.width == 500 && !session.busy }
        XCTAssertTrue(session.live)
        window.contentView?.addSubview(search)
        try await waitFor(session) { session.busy }
        session.setLive(false)
        try await Task.sleep(for: .milliseconds(550))
        XCTAssertFalse(session.live)
        XCTAssertNil(session.snapshot)
        XCTAssertTrue(session.items.isEmpty)
        XCTAssertFalse(session.overlay.isVisible)
    }
}
