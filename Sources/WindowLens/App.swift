import SwiftUI

final class Host: NSHostingView<Inspector> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var needsPanelToBecomeKey: Bool { false }
}

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var root: URL {
        let bundle = Bundle.main.bundleURL
        if bundle.pathExtension == "app" {
            return bundle.deletingLastPathComponent().deletingLastPathComponent()
        }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    }

    private let state = Session()
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var host: Host!

    static func main() {
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        status.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "WindowLens")
        let menu = NSMenu()
        for (title, action) in [("显示悬浮条", #selector(show)), ("屏幕录制权限…", #selector(settings)),
                                ("退出 WindowLens", #selector(quit))] {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
        }
        status.menu = menu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.appearance = NSAppearance(named: .darkAqua)
        host = Host(rootView: Inspector(session: state, dismiss: { [weak self] in
            self?.state.shutdown()
            self?.panel.orderOut(nil)
        }, resize: { [weak self] in DispatchQueue.main.async { self?.resize() } }))
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        show()
        if CommandLine.arguments.contains("--self-test") {
            Task { await self.check() }
        }
    }

    @objc func show() {
        state.refresh()
        resize()
        panel.orderFrontRegardless()
    }

    private func resize() {
        guard let screen = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        host.invalidateIntrinsicContentSize()
        let height = state.expanded ? max(450, ceil(host.fittingSize.height)) : 54
        let x = panel.isVisible ? panel.frame.minX : screen.maxX - 390
        let top = panel.isVisible ? panel.frame.maxY : screen.maxY - 16
        panel.setFrame(CGRect(x: min(max(x, screen.minX), screen.maxX - 372),
                              y: min(max(top - height, screen.minY), screen.maxY - height),
                              width: 372, height: height), display: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc func settings() { Self.openSettings() }
    @objc func quit() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) { state.shutdown() }

    // Render only the inspector we own. No screen permission or user window is needed.
    private func check() async {
        do {
            try await Task.sleep(for: .milliseconds(450))
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                throw LensError("无法渲染面板")
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            guard let image = rep.cgImage else { throw LensError("面板图像为空") }
            let target = Target(id: 0, pid: getpid(), name: "测试", frame: panel.frame)
            let snapshot = Snapshot(target: target, image: image)
            let build = Self.root.appendingPathComponent("build")
            try snapshot.png(region: .unit).write(to: build.appendingPathComponent("inspector.png"))
            let backend = try Backend(root: Self.root)
            defer { backend.stop() }
            let events = backend.run(snapshot: snapshot, region: .unit, model: "omni",
                                     threshold: 0.25, caption: true, limit: 8)
            var items: [Detection] = []
            for try await result in events {
                if let list = result.items { items = list }
                if let list = result.captions, let offset = result.offset {
                    for (i, caption) in list.enumerated() { items[offset + i].caption = caption }
                }
                if result.done == true { print("推理耗时 \(result.ms ?? 0) ms") }
            }
            guard items.first?.caption?.isEmpty == false else { throw LensError("未生成描述") }
            let marks = MarkView(frame: host.bounds)
            marks.clearsBackground = false
            marks.items = Array(items.enumerated()).map { ($0.offset, $0.element) }
            let annotated = NSImage(size: host.bounds.size, flipped: true) { _ in
                NSImage(cgImage: image, size: self.host.bounds.size).draw(in: self.host.bounds,
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                marks.draw(marks.bounds)
                return true
            }
            guard let result = annotated.tiffRepresentation,
                  let png = NSBitmapImageRep(data: result)?.representation(using: .png, properties: [:])
            else { throw LensError("无法生成标注预览") }
            try png.write(to: build.appendingPathComponent("overlay.png"))
            print("检出 \(items.count) 个目标，已生成 \(items.compactMap(\.caption).count) 条描述")
            exit(0)
        } catch {
            print(error.localizedDescription)
            exit(1)
        }
    }
}
