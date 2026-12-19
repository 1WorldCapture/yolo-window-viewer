import AppKit
import XCTest
@testable import WindowLens

final class LocalizationTests: XCTestCase {
    @MainActor
    func testLanguagePreferenceAndExistingMessages() throws {
        _ = NSApplication.shared
        let domain = "WindowLensTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let session = Session(defaults: defaults)
        XCTAssertEqual(session.language, .english)
        session.choose(Target(id: 0, pid: 0, name: "Example", frame: .unit))
        session.selectRegion()
        XCTAssertEqual(session.status, "Ready for manual or live detection")
        XCTAssertEqual(session.failure, Phrase.windowLost.english)

        session.language = .chinese
        XCTAssertEqual(session.status, "已就绪 · 可手动或实时识别")
        XCTAssertEqual(session.failure, Phrase.windowLost.chinese)
        XCTAssertEqual(session.overlay.marks.iconName, "图标")
        XCTAssertEqual(Session(defaults: defaults).language, .chinese)
        session.language = .english
        XCTAssertEqual(Session(defaults: defaults).language, .english)
        defaults.set("unknown", forKey: "interfaceLanguage")
        XCTAssertEqual(Session(defaults: defaults).language, .english)
    }

    @MainActor
    func testModelOutputIsPreserved() {
        _ = NSApplication.shared
        let session = Session(defaults: nil)
        var item = Detection(x: 0, y: 0, w: 1, h: 1, score: 0.9, label: "Submit")
        XCTAssertEqual(item.title(iconName: session.iconName), "Icon")
        session.language = .chinese
        XCTAssertEqual(item.title(iconName: session.iconName), "图标")
        item.caption = "Send message"
        XCTAssertEqual(item.title(iconName: session.iconName), "Send message")
        session.switchModel("/tmp/example.pt")
        item.caption = nil
        XCTAssertEqual(item.title(iconName: session.iconName), "Submit")
    }

    func testCountsAndProgress() {
        let en = AppLanguage.english
        XCTAssertEqual(en[.objects(0)], "0 objects")
        XCTAssertEqual(en[.objects(1)], "1 object")
        XCTAssertEqual(en[.objects(2)], "2 objects")
        let result = Phrase.summary(live: true, device: "MPS", ms: 42, count: 1)
        XCTAssertEqual(en[result], "Live · MPS · 42 ms · 1 candidate")
        XCTAssertEqual(AppLanguage.chinese[result], "实时 · MPS · 42 ms · 1 个候选")
        XCTAssertEqual(AppLanguage.chinese[.progress(8, 16)], "正在描述图标 · 8 / 16")
    }
}
