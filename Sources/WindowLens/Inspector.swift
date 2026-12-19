import SwiftUI

struct Inspector: View {
    @ObservedObject var session: Session
    let dismiss: () -> Void
    let resize: () -> Void
    private let mint = Color(red: 0.32, green: 0.91, blue: 0.79)

    var body: some View {
        VStack(spacing: 0) {
            toolbar.padding(.horizontal, 14).frame(height: 54)
            if session.expanded {
                Divider()
                VStack(alignment: .leading, spacing: 13) {
                    source
                    mode
                    Divider()
                    model
                    Divider()
                    controls
                    results
                }
                .padding(16)
            }
        }
        .frame(width: 372)
        .background(.ultraThickMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(0.14)))
        .environment(\.colorScheme, .dark)
        .tint(mint)
    }

    private var toolbar: some View {
        HStack(spacing: 11) {
            DragHandle().frame(width: 12, height: 26).help("拖动悬浮条")
            Image(systemName: "viewfinder").font(.title2.bold()).foregroundStyle(mint)
            Text("WindowLens").font(.system(size: 15, weight: .semibold))
            Spacer()
            Button {
                if session.live { session.setLive(false) }
                else if session.busy { session.clear() }
                else { session.run() }
            } label: {
                HStack(spacing: 5) {
                    if session.live { Image(systemName: "waveform") }
                    else if session.busy { ProgressView().controlSize(.small) }
                    Text(session.busy || session.live ? "停止" : "识别").fontWeight(.semibold)
                }
                .foregroundStyle(.black)
                .frame(width: 66, height: 29)
                .background(mint, in: RoundedRectangle(cornerRadius: 8))
            }
            .disabled(session.target == nil || session.selecting)
            .opacity(session.target == nil || session.selecting ? 0.4 : 1)
            icon(session.visible ? "eye" : "eye.slash", "显示或隐藏标注") { session.visible.toggle() }
            icon(session.expanded ? "chevron.up" : "chevron.down", "展开或收起") {
                session.expanded.toggle()
                resize()
            }
            icon("xmark", "隐藏工具并清除结果", dismiss)
        }.buttonStyle(.plain)
    }

    private func icon(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 18, height: 22).contentShape(Rectangle())
        }.buttonStyle(.plain).help(help)
    }

    private func row(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: symbol).foregroundStyle(mint)
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal, 10).frame(height: 34)
             .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 8))
             .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var source: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("目标窗口").fontWeight(.semibold)
                Spacer()
                if session.region != .unit {
                    Button("恢复整窗") { session.clear(); session.region = .unit }
                }
                Button(session.selecting ? "取消框选" : "框选区域", systemImage: "crop") {
                    session.selectRegion()
                }.disabled(session.target == nil)
            }.buttonStyle(.link)
            row(session.target?.name ?? "选择屏幕上的窗口", symbol: "macwindow") {
                session.refresh()
                let menu = NSMenu()
                for window in session.windows {
                    let size = "\(Int(window.frame.width)) × \(Int(window.frame.height))"
                    let label = "\(window.name.prefix(45))   ·   \(size)   #\(window.id)"
                    let item = menu.addItem(withTitle: label, action: #selector(WindowChoice.select), keyEquivalent: "")
                    let choice = WindowChoice { session.choose(window) }
                    item.representedObject = choice
                    item.target = choice
                    item.state = session.target?.id == window.id ? .on : .off
                }
                if menu.items.isEmpty { menu.addItem(withTitle: "当前没有可选窗口", action: nil, keyEquivalent: "") }
                menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
            }
            if !session.permitted {
                Button("允许屏幕录制以读取窗口标题和画面…") {
                    if CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() { session.refresh() }
                    else { AppDelegate.openSettings() }
                }.buttonStyle(.link).font(.caption)
            } else {
                Text(session.live ? "正在监测画面变化 · 点击停止后可切换窗口或模型" : "手动识别或开启实时识别 · 本机推理")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.disabled(session.busy || session.live)
    }

    private var mode: some View {
        HStack(spacing: 12) {
            Toggle("实时识别", isOn: Binding(get: { session.live }, set: session.setLive))
                .toggleStyle(.switch).controlSize(.small)
                .disabled(session.target == nil || session.selecting || (session.busy && !session.live))
                .help("画面变化时自动重新识别，关闭后停止采集并清空标注")
            Toggle("复用截图", isOn: $session.reuse)
                .disabled(session.live || session.busy || session.snapshot == nil)
                .help("切换模型时保留这次画面，取消勾选后下次识别将重新截图")
            Spacer()
            if let image = session.snapshot?.image {
                Text("\(image.width) × \(image.height)").monospacedDigit().foregroundStyle(.secondary)
            }
            Text(session.region == .unit ? "整窗" : "局部区域").foregroundStyle(mint)
        }.font(.caption)
    }

    private var model: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("检测模型").fontWeight(.semibold)
                Spacer()
                Button("添加模型", systemImage: "plus", action: session.importModel).buttonStyle(.link)
            }
            Menu {
                Button("OmniParser · icon_detect_v3") { session.switchModel("omni") }
                if !session.models.isEmpty { Divider() }
                ForEach(session.models, id: \.self) { path in
                    Button(path) { session.switchModel(path) }
                }
            } label: {
                Label(session.name, systemImage: "cube").lineLimit(1)
            }.controlSize(.large).frame(maxWidth: .infinity)
            HStack {
                if session.model == "omni" {
                    Toggle("图标描述 · icon_caption", isOn: $session.captions)
                    Spacer()
                    Picker("描述数量", selection: $session.limit) {
                        ForEach([8, 16, 32, 0], id: \.self) { n in
                            Text(n == 0 ? "全部" : "前 \(n) 个").tag(n)
                        }
                    }.labelsHidden().frame(width: 92).disabled(!session.captions)
                } else {
                    Text(session.model).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .help(session.model)
                    Spacer()
                    Button("从列表移除", action: session.removeModel).buttonStyle(.link)
                }
            }.font(.caption)
        }.disabled(session.busy || session.selecting || session.live)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack {
                Text("置信度").fontWeight(.medium)
                Slider(value: $session.threshold, in: 0.05...0.95, step: 0.01)
                Text(session.threshold.formatted(.percent.precision(.fractionLength(0))))
                    .foregroundStyle(mint).monospacedDigit().frame(width: 38, alignment: .trailing)
            }
            Picker("标注方式", selection: $session.style) {
                ForEach(MarkStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented)
        }
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(session.filtered.count) 个目标").fontWeight(.semibold)
                Spacer()
                Text(session.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if let failure = session.failure {
                        Text(failure).font(.caption).foregroundStyle(.orange).textSelection(.enabled)
                    }
                    if session.filtered.isEmpty && session.failure == nil {
                        Text(session.items.isEmpty ? (session.snapshot != nil && !session.busy ? "未检出目标" : "识别后在这里查看目标和分数") : "当前阈值下没有目标，试试降低置信度")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 80)
                    }
                    ForEach(session.filtered, id: \.0) { index, item in
                        HStack(alignment: .firstTextBaseline) {
                            Text("#\(index + 1)").foregroundStyle(mint).frame(width: 38, alignment: .leading)
                            Text(item.title).lineLimit(2)
                            Spacer()
                            Text(item.percent).foregroundStyle(.secondary)
                        }.font(.system(size: 12)).monospacedDigit()
                         .padding(.horizontal, 8).padding(.vertical, 5)
                         .background(.white.opacity(index == session.focus ? 0.13 : 0.035),
                                     in: RoundedRectangle(cornerRadius: 6))
                         .contentShape(Rectangle())
                         .onHover { inside in
                             if inside { session.focus = index }
                             else if session.focus == index { session.focus = nil }
                         }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 110)
        }
    }
}

private final class WindowChoice: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func select() { action() }
}

struct DragHandle: NSViewRepresentable {
    final class Handle: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func draw(_ dirtyRect: NSRect) {
            NSColor.lightGray.setFill()
            for x in [2, 8] {
                for y in [6, 12, 18] { NSBezierPath(ovalIn: CGRect(x: x, y: y, width: 2, height: 2)).fill() }
            }
        }
    }
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ nsView: Handle, context: Context) {}
}
