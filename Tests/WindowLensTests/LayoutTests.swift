import XCTest
@testable import WindowLens

final class LayoutTests: XCTestCase {
    func testNegativeMonitorAndRetinaCrop() {
        let t = Target(id: 1, pid: 42, name: "", frame: CGRect(x: -1200, y: -80, width: 800, height: 600))
        XCTAssertEqual(t.panelFrame(primaryHeight: 1080), CGRect(x: -1200, y: 560, width: 800, height: 600))
        let region = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        let detection = CGRect(x: 0.5, y: 0, width: 0.25, height: 0.5)
        XCTAssertEqual(region.scaled(to: CGSize(width: 1600, height: 1200)),
                       CGRect(x: 400, y: 300, width: 800, height: 600))
        XCTAssertEqual(detection.inside(region).scaled(to: t.frame.size),
                       CGRect(x: 400, y: 150, width: 100, height: 150))
    }

    func testWindowMoveAndOcclusion() {
        let t = Target(id: 3, pid: 4, name: "", frame: CGRect(x: 0, y: 0, width: 150, height: 200))
        let moved = Target(id: 3, pid: 4, name: "", frame: t.frame.offsetBy(dx: 50, dy: 50))
        let front = Target(id: 5, pid: 4, name: "", frame: CGRect(x: 0, y: 100, width: 80, height: 300))
        let result = t.visibleArea(in: [front, moved])
        XCTAssertEqual(result?.0.frame, moved.frame)
        XCTAssertEqual(result?.1, [CGRect(x: 0, y: 50, width: 30, height: 150)])
        XCTAssertEqual(t.visibleArea(in: [moved, front])?.1, [])
    }

    func testRejectsStaleWindow() {
        let t = Target(id: 3, pid: 4, name: "", frame: .unit)
        XCTAssertNil(t.visibleArea(in: []))
        XCTAssertNil(t.visibleArea(in: [Target(id: 3, pid: 5, name: "", frame: .unit)]))
        XCTAssertNil(t.visibleArea(in: [Target(id: 3, pid: 4, name: "", frame: .zero)]))
    }

    func testDecodesDetection() throws {
        let raw = #"{"items":[{"x":0.1,"y":0.3,"w":0.2,"h":0.5,"score":0.814,"label":"按钮"}]}"#
        let result = try JSONDecoder().decode(Response.self, from: Data(raw.utf8))
        var item = try XCTUnwrap(result.items?.first)
        XCTAssertEqual(item.percent, "81%")
        XCTAssertEqual(item.title(iconName: nil), "按钮")
        item.caption = "搜索"
        XCTAssertEqual(item.title(iconName: nil), "搜索")
    }
}
