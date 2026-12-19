import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class Session: ObservableObject {
    @Published var windows = [Target]()
    @Published var target: Target?
    private let defaults: UserDefaults?
    @Published var language: AppLanguage {
        didSet {
            defaults?.set(language.rawValue, forKey: "interfaceLanguage")
            redraw()
        }
    }
    @Published var models: [String]
    @Published var model: String
    @Published var captions = true
    @Published var limit = 16
    @Published var threshold = 0.25 { didSet { focus = nil } }
    @Published var style = MarkStyle.label { didSet { redraw() } }
    @Published var visible = true { didSet { redraw() } }
    @Published var reuse = false
    @Published var region = CGRect.unit
    @Published var selecting = false
    @Published var busy = false
    @Published private(set) var live = false
    @Published private var message = Phrase.initial
    @Published private var issue: Phrase?
    var status: String { language[message] }
    var failure: String? { issue.map { language[$0] } }
    var iconName: String? { model == "omni" ? language[.icon] : nil }
    @Published var items = [Detection]()
    @Published var snapshot: Snapshot?
    @Published var focus: Int? { didSet { redraw() } }
    @Published var expanded = true
    @Published var permitted = CGPreflightScreenCaptureAccess()

    let overlay = MarkPanel()
    private var backend: Backend?
    private var generation = 0
    private var timer: Timer?
    private var tracked: Target?
    private var reader: Task<Void, Never>?
    private var pending: Snapshot?
    private var lastChange = ContinuousClock.now
    private var inMotion = false
    private var outdatedSince: ContinuousClock.Instant?

    var filtered: [(Int, Detection)] {
        items.enumerated().filter { $0.element.score >= threshold }.map { ($0.offset, $0.element) }
    }

    var name: String {
        model == "omni" ? "OmniParser · icon_detect_v3" : URL(fileURLWithPath: model).lastPathComponent
    }

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        language = AppLanguage(rawValue: defaults?.string(forKey: "interfaceLanguage") ?? "") ?? .english
        models = defaults?.stringArray(forKey: "detectors") ?? []
        model = defaults?.string(forKey: "model") ?? "omni"
        if !models.contains(model) { model = "omni" }
        refresh()
    }

    func refresh() {
        permitted = CGPreflightScreenCaptureAccess()
        windows = Target.list()
        if let target {
            if let current = windows.first(where: target.matches) {
                self.target = current
            } else {
                choose(nil)
            }
        }
    }

    func choose(_ window: Target?) {
        clear()
        target = window
        region = .unit
        message = window == nil ? .choose : .ready
    }

    func switchModel(_ path: String) {
        guard path != model else { return }
        clear(keepFrame: reuse)
        model = path
        defaults?.set(model, forKey: "model")
        message = snapshot == nil ? .switched : .retained
    }

    func importModel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "pt") ?? .data]
        panel.message = language[.importHint]
        panel.prompt = language[.add]
        panel.level = .popUpMenu
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = url.standardizedFileURL.path
        if !models.contains(path) {
            models.append(path)
            defaults?.set(models, forKey: "detectors")
        }
        switchModel(path)
    }

    func removeModel() {
        guard model != "omni" else { return }
        models.removeAll { $0 == model }
        defaults?.set(models, forKey: "detectors")
        switchModel("omni")
    }

    func clear(keepFrame: Bool = false) {
        generation += 1
        reader?.cancel()
        reader = nil
        pending = nil
        outdatedSince = nil
        live = false
        if busy { backend?.stop(); backend = nil }
        busy = false
        selecting = false
        overlay.select(nil)
        items = []
        focus = nil
        issue = nil
        if !keepFrame {
            timer?.invalidate()
            timer = nil
            tracked = nil
            snapshot = nil
            reuse = false
        }
        message = .cleared
    }

    func selectRegion() {
        if selecting { clear(); return }
        guard let target, let current = Target.list().first(where: target.matches) else {
            issue = .windowLost
            return
        }
        clear()
        selecting = true
        message = .selecting
        track(current)
        guard selecting else { return }
        overlay.select { [weak self] rect in
            guard let self else { return }
            clear()
            if let rect { region = rect }
            message = rect == nil ? .cancelled : .selected
        }
    }

    private func track(_ window: Target) {
        tracked = window
        timer?.invalidate()
        tick()
        guard tracked != nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard let tracked else { return }
        let stack = Target.list(includingViewer: tracked.pid == getpid())
        guard let (window, covered) = tracked.visibleArea(in: stack) else {
            if live, let current = stack.first(where: tracked.matches) {
                startLive(resizing: true, window: current)
                return
            }
            clear()
            message = .changed
            return
        }
        overlay.position(window, covered: covered)
        if let outdatedSince, outdatedSince.duration(to: .now) >= .milliseconds(650) {
            // Do not leave old boxes over new content while a slow batch finishes.
            self.outdatedSince = nil
            items = []
            focus = nil
        }
    }

    func redraw() {
        guard !selecting else { return }
        let marks = overlay.marks
        marks.items = filtered
        marks.region = region
        marks.style = style
        marks.iconName = iconName
        marks.focus = marks.items.contains(where: { $0.0 == focus }) ? focus : nil
        marks.needsDisplay = true
        if visible && !marks.items.isEmpty && tracked != nil {
            overlay.orderFrontRegardless()
        } else {
            overlay.orderOut(nil)
        }
    }

    func setLive(_ enabled: Bool) {
        if enabled {
            guard let target, !busy, !selecting, !live else { return }
            startLive(resizing: false, window: target)
        } else if live {
            clear()
            message = .stopped
        }
    }

    private func startLive(resizing: Bool, window: Target) {
        clear()
        live = true
        if !resizing { visible = true }
        let ticket = generation
        message = resizing ? .resizing : .starting
        reader = Task {
            do {
                if resizing { try await Task.sleep(for: .milliseconds(250)) }
                guard ticket == generation else { return }
                guard let current = Target.list(includingViewer: window.pid == getpid())
                    .first(where: window.matches) else { throw LensError.changed }
                target = current
                track(current)
                guard ticket == generation else { return }
                try await LiveCapture(region: region).watch(current) { [weak self] frame in
                    guard let self, ticket == self.generation else { return }
                    self.receive(frame, ticket: ticket)
                }
                if ticket == generation { throw LensError(.interrupted) }
            } catch {
                fail(error, ticket: ticket)
            }
        }
    }

    // Keep exactly one pending frame. Only this loop submits jobs to the worker.
    private func receive(_ frame: Snapshot, ticket: Int) {
        guard frame.target.frame.size == tracked?.frame.size else { tick(); return }
        let now = ContinuousClock.now
        inMotion = snapshot != nil && lastChange.duration(to: now) < .milliseconds(400)
        lastChange = now
        if !items.isEmpty && outdatedSince == nil { outdatedSince = now }
        pending = frame
        guard !busy else { return }
        busy = true
        Task {
            defer { if ticket == generation { busy = false } }
            do {
                while ticket == generation, let next = pending {
                    pending = nil
                    snapshot = next
                    permitted = true
                    try await infer(next, ticket: ticket)
                }
            } catch {
                fail(error, ticket: ticket)
            }
        }
    }

    func run() {
        guard let target, !live, !busy, !selecting else { return }
        clear(keepFrame: reuse)
        let ticket = generation
        busy = true
        visible = true
        message = snapshot == nil ? .capturing : .reusing
        Task {
            defer { if ticket == generation { busy = false } }
            do {
                if snapshot == nil {
                    let shot = try await Snapshot.capture(target)
                    guard ticket == generation else { return }
                    snapshot = shot
                    permitted = true
                    track(shot.target)
                }
                guard ticket == generation, let snapshot else { return }
                try await infer(snapshot, ticket: ticket)
            } catch {
                fail(error, ticket: ticket)
            }
        }
    }

    private func infer(_ frame: Snapshot, ticket: Int) async throws {
        if backend == nil { backend = try Backend(root: AppDelegate.root) }
        guard let backend else { return }
        let started = ContinuousClock.now
        message = live ? .detectingLive : .detecting
        let describe = model == "omni" && captions
        let events = backend.run(snapshot: frame, region: region, model: model,
                                 threshold: 0.05, caption: describe, limit: limit, paced: live)
        var device = ""
        var count = 0
        for try await event in events {
            guard ticket == generation else { return }
            if event.ready == true {
                // Defer expensive caption batches until the window settles.
                if pending == nil {
                    try await Task.sleep(until: lastChange.advanced(by: .milliseconds(350)), clock: .continuous)
                }
                guard ticket == generation else { return }
                try backend.continueCaptions(pending == nil)
                continue
            }
            if let results = event.items {
                // Drop superseded stills. During continuous motion show successive completed
                // detections rather than starving the overlay while frames arrive faster.
                if pending != nil && (!inMotion ||
                    lastChange.duration(to: .now) > .milliseconds(250) ||
                    started.duration(to: .now) > .seconds(2)) { continue }
                outdatedSince = pending == nil ? nil : .now
                items = results
                focus = nil
                device = event.device?.uppercased() ?? ""
                count = limit == 0 ? items.count : min(limit, items.count)
                message = describe && count > 0 ? .progress(0, count) : .complete
            }
            guard pending == nil else { continue }
            if let offset = event.offset, let list = event.captions {
                for (i, text) in list.enumerated() where items.indices.contains(offset + i) {
                    items[offset + i].caption = text
                }
                message = .progress(offset + list.count, count)
                redraw()
            }
            if event.done == true {
                message = .summary(live: live, device: device, ms: event.ms ?? 0, count: items.count)
            }
        }
    }

    private func fail(_ error: Error, ticket: Int) {
        guard ticket == generation else { return }
        let wasLive = live
        if live { clear() }
        backend?.stop()
        backend = nil
        permitted = CGPreflightScreenCaptureAccess()
        message = wasLive ? .stopped : (items.isEmpty ? .failed : .captionFailed)
        issue = (error as? LensError)?.message ?? Phrase(error.localizedDescription, error.localizedDescription)
    }

    func shutdown() {
        clear()
        backend?.stop()
        backend = nil
    }
}
