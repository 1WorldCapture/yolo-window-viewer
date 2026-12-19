import Combine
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

    private let state = Session(defaults: CommandLine.arguments.contains("--self-test") ? nil : .standard)
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var host: Host!
    private var languageObserver: AnyCancellable?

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
        languageObserver = state.$language.removeDuplicates().sink { [weak self] language in
            self?.updateMenu(language)
        }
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

    private func updateMenu(_ ui: AppLanguage) {
        let menu = NSMenu()
        for (title, action) in [(ui[.showPanel], #selector(show)), (ui[.settings], #selector(settings))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        let languages = NSMenu()
        for language in AppLanguage.allCases {
            let item = languages.addItem(withTitle: language.name, action: #selector(selectLanguage(_:)),
                                         keyEquivalent: "")
            item.target = self
            item.representedObject = language
            item.state = language == ui ? .on : .off
        }
        menu.addItem(withTitle: ui[.language], action: nil, keyEquivalent: "").submenu = languages
        menu.addItem(.separator())
        menu.addItem(withTitle: ui[.quit], action: #selector(quit), keyEquivalent: "").target = self
        status.menu = menu
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        if let language = sender.representedObject as? AppLanguage { state.language = language }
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
            let backend = try Backend(root: Self.root)
            defer { backend.stop() }
            try await renderPreview(backend: backend, suffix: "")
            guard let menu = status.menu,
                  let languages = menu.item(withTitle: "Language")?.submenu,
                  let item = languages.item(withTitle: AppLanguage.chinese.name) else {
                throw LensError("Language menu unavailable.")
            }
            languages.performActionForItem(at: languages.index(of: item))
            guard state.language == .chinese, status.menu?.item(withTitle: state.language[.language]) != nil else {
                throw LensError("Could not switch the menu language.")
            }
            try await renderPreview(backend: backend, suffix: "-zh-CN")
            exit(0)
        } catch {
            print(error.localizedDescription)
            exit(1)
        }
    }

    private func renderPreview(backend: Backend, suffix: String) async throws {
        try await Task.sleep(for: .milliseconds(450))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw LensError("Could not render the panel.")
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let image = rep.cgImage else { throw LensError("Empty panel image.") }
        let target = Target(id: 0, pid: getpid(), name: "WindowLens", frame: panel.frame)
        let snapshot = Snapshot(target: target, image: image)
        let build = Self.root.appendingPathComponent("build")
        try snapshot.png(region: .unit).write(to: build.appendingPathComponent("inspector\(suffix).png"))
        let events = backend.run(snapshot: snapshot, region: .unit, model: "omni",
                                 threshold: 0.25, caption: true, limit: 8)
        var items: [Detection] = []
        for try await result in events {
            if let list = result.items { items = list }
            if let list = result.captions, let offset = result.offset {
                for (i, caption) in list.enumerated() { items[offset + i].caption = caption }
            }
            if result.done == true { print("Inference took \(result.ms ?? 0) ms") }
        }
        guard items.first?.caption?.isEmpty == false else { throw LensError("No captions generated.") }
        let marks = MarkView(frame: host.bounds)
        marks.iconName = state.iconName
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
        else { throw LensError("Could not render the overlay.") }
        try png.write(to: build.appendingPathComponent("overlay\(suffix).png"))
        print("\(state.language.name) · \(items.count) objects, \(items.compactMap(\.caption).count) captions")
    }
}
