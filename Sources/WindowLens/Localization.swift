import Foundation

enum AppLanguage: String, CaseIterable {
    case english = "en"
    case chinese = "zh-Hans"

    var name: String {
        switch self {
        case .english: "English"
        case .chinese: "简体中文"
        }
    }

    subscript(_ phrase: Phrase) -> String {
        switch self {
        case .english: phrase.english
        case .chinese: phrase.chinese
        }
    }
}

// Store both forms until render time so an active session can change language in place.
struct Phrase: Sendable {
    let english: String
    let chinese: String

    init(_ english: String, _ chinese: String) {
        self.english = english
        self.chinese = chinese
    }

    // Toolbar and menu bar
    static let language = Phrase("Language", "语言")
    static let drag = Phrase("Drag to move the panel", "拖动悬浮条")
    static let detect = Phrase("Detect", "识别")
    static let stop = Phrase("Stop", "停止")
    static let visibility = Phrase("Show or hide the overlay", "显示或隐藏标注")
    static let expand = Phrase("Expand or collapse the panel", "展开或收起")
    static let dismiss = Phrase("Hide the panel and clear results", "隐藏工具并清除结果")
    static let showPanel = Phrase("Show WindowLens", "显示悬浮条")
    static let settings = Phrase("Screen Recording Permissions…", "屏幕录制权限…")
    static let quit = Phrase("Quit WindowLens", "退出 WindowLens")

    // Capture
    static let target = Phrase("Target window", "目标窗口")
    static let restore = Phrase("Use full window", "恢复整窗")
    static let cancel = Phrase("Cancel", "取消框选")
    static let region = Phrase("Select region", "框选区域")
    static let choose = Phrase("Choose a window", "选择屏幕上的窗口")
    static let unavailable = Phrase("No windows available", "当前没有可选窗口")
    static let grant = Phrase("Allow screen recording to read window titles and content…", "允许屏幕录制以读取窗口标题和画面…")
    static let liveHint = Phrase("Monitoring changes. Stop to switch windows or models.", "正在监测画面变化 · 点击停止后可切换窗口或模型")
    static let manualHint = Phrase("Detect once or follow changes live. Runs locally.", "手动识别或开启实时识别 · 本机推理")
    static let live = Phrase("Live detection", "实时识别")
    static let liveHelp = Phrase("Update when the view changes. Turn off to stop capture and clear results.", "画面变化时自动重新识别，关闭后停止采集并清空标注")
    static let reuse = Phrase("Reuse screenshot", "复用截图")
    static let reuseHelp = Phrase("Keep the same frame when switching models. Turn off to capture a new frame next time.", "切换模型时保留这次画面，取消勾选后下次识别将重新截图")
    static let full = Phrase("Full", "整窗")
    static let partial = Phrase("Region", "局部区域")

    // Models and results
    static let detector = Phrase("Detection model", "检测模型")
    static let add = Phrase("Add model", "添加模型")
    static let remove = Phrase("Remove from list", "从列表移除")
    static let importHint = Phrase("Choose trusted Ultralytics detection weights. Loading a .pt file can execute code.", "选择可信来源的 Ultralytics 检测权重。加载 .pt 文件可能执行其中的代码。")
    static let captions = Phrase("Icon captions · icon_caption", "图标描述 · icon_caption")
    static let limit = Phrase("Caption limit", "描述数量")
    static let confidence = Phrase("Confidence", "置信度")
    static let style = Phrase("Overlay labels", "标注方式")
    static let boxes = Phrase("Boxes only", "仅框")
    static let numbers = Phrase("Numbers", "编号")
    static let scores = Phrase("Names and scores", "名称与分数")
    static let icon = Phrase("Icon", "图标")
    static let noResults = Phrase("No objects detected", "未检出目标")
    static let empty = Phrase("Detected objects and scores will appear here.", "识别后在这里查看目标和分数")
    static let filtered = Phrase("No matches. Try lowering the confidence threshold.", "当前阈值下没有目标，试试降低置信度")

    static func top(_ n: Int) -> Phrase {
        n == 0 ? Phrase("All", "全部") : Phrase("Top \(n)", "前 \(n) 个")
    }

    static func objects(_ n: Int) -> Phrase {
        Phrase(n == 1 ? "1 object" : "\(n) objects", "\(n) 个目标")
    }

    // Session status
    static let initial = Phrase("Choose a window to start", "选择一个窗口开始评测")
    static let ready = Phrase("Ready for manual or live detection", "已就绪 · 可手动或实时识别")
    static let switched = Phrase("Model changed. Click Detect.", "已切换模型 · 点击识别")
    static let retained = Phrase("Same frame. Click Detect to compare.", "已保留截图 · 点击识别以对比")
    static let cleared = Phrase("Results cleared", "已清除结果")
    static let selecting = Phrase("Drag to select. Right-click to cancel.", "拖动框选检测区域 · 右键取消")
    static let cancelled = Phrase("Selection cancelled", "已取消框选")
    static let selected = Phrase("Region selected. Click Detect.", "已框选 · 点击识别")
    static let changed = Phrase("Window changed. Run detection again.", "窗口已变化，请重新识别")
    static let stopped = Phrase("Live detection stopped", "实时识别已停止")
    static let resizing = Phrase("Adjusting to window size…", "正在适配窗口大小…")
    static let starting = Phrase("Starting live detection…", "正在启动实时识别…")
    static let capturing = Phrase("Capturing window…", "正在截取窗口…")
    static let reusing = Phrase("Reading saved frame…", "正在读取保留的截图…")
    static let detectingLive = Phrase("Live detection in progress…", "实时检测中…")
    static let detecting = Phrase("Detecting… First run may take longer.", "正在检测 · 首次加载模型可能较慢")
    static let complete = Phrase("Detection complete", "检测完成")
    static let failed = Phrase("Detection failed", "识别失败")
    static let captionFailed = Phrase("Captions failed. Boxes retained.", "图标描述失败，已保留检测框")

    static func progress(_ current: Int, _ total: Int) -> Phrase {
        Phrase("Captioning icons · \(current) / \(total)", "正在描述图标 · \(current) / \(total)")
    }

    static func summary(live: Bool, device: String, ms: Int, count: Int) -> Phrase {
        let timing = "\(device) · \(ms) ms · \(count)"
        return Phrase((live ? "Live · " : "") + timing + (count == 1 ? " candidate" : " candidates"),
                      (live ? "实时 · " : "") + timing + " 个候选")
    }

    // Application errors
    static let windowLost = Phrase("Window closed, minimized, or resized. Select it again or retry.", "窗口已关闭、最小化或改变大小，请重新选择或识别")
    static let permission = Phrase("Allow screen recording in System Settings, then reopen WindowLens.", "请在系统设置中允许屏幕录制，然后重新打开 WindowLens")
    static let cropFailed = Phrase("Could not read the selection. Select the region again.", "无法读取选区，请重新框选")
    static let frameFailed = Phrase("Could not read the window.", "无法读取窗口画面")
    static let emptyFrame = Phrase("The window image is empty.", "窗口图像为空")
    static let reselect = Phrase("Select the region again.", "请重新框选区域")
    static let conversionFailed = Phrase("Could not convert the window image.", "无法转换窗口图像")
    static let interrupted = Phrase("Window capture was interrupted.", "窗口采集已中断")
    static let missingRuntime = Phrase("Python environment missing. Run ./build.sh in the project folder.", "未找到推理环境，请在项目中运行 ./build.sh")
    static let workerStopped = Phrase("Inference stopped. Retry or check the model and Python environment.", "推理服务已退出，请重新识别。若问题持续，请检查模型及运行环境")
    static let missingWeights = Phrase("Local .pt file not found. Add the model again.", "找不到本地 .pt 权重，请重新添加模型")
    static let unsupportedModel = Phrase("Only Ultralytics object detection models are supported.", "目前仅支持 Ultralytics 目标检测模型")
}
