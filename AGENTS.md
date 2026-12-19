# WindowLens 协作指南

## 项目与目录

WindowLens 在 macOS 上选取单个窗口，在本机运行目标检测，再用鼠标可穿透的透明面板显示结果。项目文档和面向用户的提示用中文，代码注释用英文。

- `Sources/WindowLens/` 负责 SwiftUI 控制面板、AppKit 标注层、ScreenCaptureKit 采集、会话状态以及 Python 子进程。
- `engine/` 负责推理协议、检测器适配和图标描述。`Tests/WindowLensTests/` 与 `engine/tests/` 分别覆盖 Swift 和 Python。
- `scripts/` 存放应用图标、模型下载脚本和校验清单。`models/` 是本机下载目录，包含权重、处理器和运行时导入的 Python 代码。更新上游版本时同步检查下载脚本、文件清单和校验值。
- `docs/images/` 存放经检查的应用自测示例。自测只写入 `build/`，不会自动更新公开图片。

## 运行与签名

从仓库根目录执行 `./build.sh`，再运行 `open build/WindowLens.app`。依赖和模型已准备好时，修改 Swift 后可用 `./build.sh --app-only`。修改 Python 后要退出并重新打开应用，让常驻进程加载新代码。悬浮条的关闭按钮会释放当前会话，完整退出请使用菜单栏取景框菜单。

应用从包路径向上两级定位项目根目录。改变产物位置时，同时检查 `AppDelegate.root`、子进程的工作目录和 `.venv/bin/python`。保留 `com.1worldcapture.WindowLens` 与已有的签名身份校验。不要用临时签名绕过缺失的证书。调试录屏授权时使用打包后的应用，测试进程的授权不能代表应用授权。

## 采集与推理约定

- 目标窗口由窗口编号与进程编号共同标识。Quartz 屏幕坐标和 AppKit 屏幕坐标的纵轴相反，换算时使用主屏高度。截图单位是像素，面板单位是点。检测框以选区左上角为原点，按选区归一化，渲染时先映射到选区再映射到窗口。回归时覆盖 Retina、负坐标显示器和局部选区。
- 手动模式允许复用同一帧。实时模式只比较选区内的像素，每次只执行一个推理请求，忙时替换待处理帧。切换会话、窗口尺寸改变或停止后，旧任务不能再更新标注。隐藏标注与停止采集是两个独立操作。
- `Backend.swift` 和 `engine/worker.py` 共享二进制管道。请求是一行 JSON，紧跟 `length` 指定字节数的 PNG。响应是逐行 JSON，标准输出只承载协议，日志走标准错误。读取响应时不能等待固定长度填满，常驻进程会等待下一次请求。
- 实时描述启用 `paced` 时，Python 在每个批次前发送 `ready`。Swift 回写单字节 `0x01` 继续，或 `0x00` 放弃剩余批次。修改协议时同步更新两端，验证中途取消和下一帧识别。
- 新检测器接收 RGB 图像与候选阈值，通过 `detection` 统一输出框、置信度和标签。在 `Pipeline.detect` 和 Swift 模型菜单中接入。区分 OmniParser 的 TorchScript 原始输出与 Ultralytics 权重，不能仅按 `.pt` 后缀判断模型结构。

## 验证

- 检查 Swift 和 Python 逻辑时运行 `swift test` 和 `.venv/bin/python -m unittest discover -s engine/tests`。
- 修改模型适配或管道时运行 `.venv/bin/python engine/tests/smoke.py`。可追加可信的 Ultralytics 权重路径，验证同一进程内切换模型。
- 修改采集、实时调度或标注时运行 `WINDOWLENS_CAPTURE_TEST=1 WINDOWLENS_LIVE_TEST=1 swift test`。这些测试只使用测试进程创建的窗口。检查日志中的跳过项，区分已执行与因权限跳过的用例。
- 修改打包或面板时运行 `codesign --verify --strict --verbose=2 build/WindowLens.app` 和 `build/WindowLens.app/Contents/MacOS/WindowLens --self-test`，检查两张预览图。涉及签名调整时，还要验证新版应用满足旧版的指定要求。

## Handcraft

<!-- Human-maintained. Do not edit in agents-md skill updates. -->
