# WindowLens

[English](README.md) | **简体中文**

**在 macOS 窗口上直接查看目标检测结果。** 选一个窗口，加载本地 YOLO 模型，检测框就会叠加在原界面上。标注层允许点击和滚动穿透，可以边操作边观察漏检、误检和定位偏差。

内置 [OmniParser](https://huggingface.co/microsoft/OmniParser-v2.0/tree/main) 的 `icon_detect_v3` 和 `icon_caption`，支持整窗、局部框选、实时更新和同一帧的多模型对比。截图和推理都在本机完成。

<p align="center">
  <img src="docs/images/inspector-zh-CN.png" width="310" alt="WindowLens 面板，包含窗口选择、实时识别、模型和置信度设置">
  <img src="docs/images/overlay-zh-CN.png" width="310" alt="OmniParser 检测该面板后绘制的目标框、图标描述和置信度">
</p>

上图来自应用自测。左侧是控制面板，右侧是模型对同一张图的原始预测。标签中的百分比表示检测框置信度，图标描述也可能出错。

[从源码启动](#从源码启动) · [第一次识别](#第一次识别) · [实时识别](#实时识别) · [对比模型](#对比模型) · [开发与验证](#开发与验证)

## 从源码启动

当前面向 **Apple 芯片 Mac，macOS 14.4 或更高版本**。请准备好以下环境。

- Xcode 和命令行工具。使用 `xcode-select -p` 确认开发工具路径。
- [uv](https://docs.astral.sh/uv/getting-started/installation/)，用于准备 Python 3.12 环境并按 `uv.lock` 安装依赖。
- 当前用户钥匙串中有效的 **Apple Development** 代码签名身份。可在 Xcode 的账号设置中管理开发证书。用以下命令确认本机可用的签名身份。

```bash
security find-identity -v -p codesigning
```

只有一张有效开发证书时，直接运行以下命令。

```bash
git clone https://github.com/1WorldCapture/yolo-window-viewer.git
cd yolo-window-viewer
./build.sh
open build/WindowLens.app
```

有多张证书时，可把构建命令换成 `SIGN_IDENTITY="证书的 SHA-1 指纹" ./build.sh`。首次构建需要联网，除 Python 依赖外还会从 Hugging Face 下载约 1.37 GB 的模型、处理器及配套代码。下载脚本固定上游版本，并依据 [校验清单](scripts/models.sha256) 逐项检查 SHA-256。准备完成后可离线推理。

> **请保留项目目录结构。** 应用从 `build/WindowLens.app` 的上两级目录定位 `.venv/`、`engine/` 和 `models/`。单独把应用拖到「应用程序」目录会导致推理环境无法加载。

## 第一次识别

WindowLens 首次启动默认使用英文。点击面板顶部的地球图标，或打开 macOS 菜单栏的取景框图标，选择「Language」→「简体中文」。应用会记住语言偏好，实时识别时切换语言也会保留检测结果。模型生成的描述和自定义类别名保留原文，系统对话框遵循 macOS 的语言设置。

1. 打开悬浮条，在「目标窗口」下选择当前桌面上的窗口。同名窗口可按尺寸和窗口编号区分。首次使用时为 WindowLens 开启系统的屏幕录制权限，若 macOS 要求重启应用，从菜单栏取景框图标退出后再打开。
2. 默认检测整个窗口。只看工具栏或聊天区时，点「框选区域」并拖出矩形，右键取消，点「恢复整窗」清除选区。拖动悬浮条左侧的六个点可以移动面板。
3. 选用内置 OmniParser，点击「识别」。检测框先显示，图标描述按置信度从高到低分批补上。首次推理需要加载模型。
4. 调整置信度滑块，或在「仅框」「编号」「名称与分数」之间切换。这些操作直接筛选和绘制当前结果。标签过密时可以把鼠标悬停在结果列表的一行上，单独查看对应的框。

手动模式只在点击「识别」时取图。窗口移动时标注跟随，调整大小后清空。滚动或切换页面后，请再次识别，或开启实时模式。

## 实时识别

打开「实时识别」后，WindowLens 只采集选中的窗口，每秒最多检查 5 帧。检测区域内的像素发生变化才会触发推理。实际刷新速度取决于设备、模型和图标数量。

- **连续滚动时**，推理期间只保留最新一帧等待处理，避免停止滚动后继续处理积压截图。画面稳定约 350 毫秒后再分批生成图标描述。只关心检测框时，可以在启动前关闭「图标描述」。
- **调整窗口大小时**，应用会按原来的选区比例重新采集。最小化、关闭窗口或离开当前桌面后，实时识别会停止。
- **收起面板后**，实时识别继续运行。眼睛按钮只切换标注显示。点击「停止」或关闭实时开关才会停止采集并清空结果。切换窗口、选区或模型前请先停止。

光标闪烁、时钟、视频和动画都可能触发更新。可以框选需要观察的区域，排除不相关的动态内容。

## 对比模型

| 模型 | 如何选择 | 输出 |
| --- | --- | --- |
| OmniParser `icon_detect_v3` | 在内置模型菜单中选择 | YOLOv9-E 检测到的可交互区域及置信度 |
| OmniParser `icon_caption` | 使用内置检测器并勾选「图标描述」 | [Florence-2](https://huggingface.co/microsoft/Florence-2-base) 根据每个候选框内的图像生成描述，通常为英文 |
| 本地 Ultralytics 检测模型 | 点击「添加模型」并选择 `.pt` 文件 | 权重自带的类别名称、位置和置信度 |

只加载可信来源的权重，加载 `.pt` 时可能执行文件中的代码。当前导入入口支持 Ultralytics 的目标检测任务，不支持任意 TorchScript、分类或分割模型。内置 `icon_detect_v3` 使用专门的 TorchScript 解码器。图标描述不包含 OCR。

### 用相同输入比较两份权重

1. 关闭实时模式，用模型 A 做一次手动识别，查看检测框和耗时。
2. 勾选「复用截图」，切换到模型 B，再点击「识别」。两次推理使用同一张截图和选区，面板会显示最新一次结果。对比期间保持窗口内容不变，以便对照原画面。
3. 取消「复用截图」后，再次识别会获取新画面。开启实时模式也会取消复用。

候选框最低置信度为 5%，显示阈值可以单独调整。耗时包含模型首次加载和已启用的描述，实时模式还包含等待画面稳定的时间，不含截图和进程启动。比较推理速度时，建议先分别预热模型，并保持图标描述设置一致。

## 隐私与常见问题

普通识别通过 ScreenCaptureKit 采集指定窗口。图像在内存中经本机管道传给 Python 子进程，应用不会自动保存或上传截图。语言、模型路径和最近一次选择的模型保存在本机偏好中。从列表移除模型不会删除权重文件。下方的应用自测会为每种语言各保存一张面板预览图和一张标注图。

| 现象 | 处理方式 |
| --- | --- |
| 找不到目标窗口 | 将窗口恢复到当前桌面，重新打开选择框。受保护画面、菜单和独立子窗口可能无法采集。 |
| 更新后又提示录屏授权 | 确认启动的是项目内签名后的应用。若从旧临时签名迁移，退出应用，在系统设置的「隐私与安全性 → 屏幕与系统音频录制」中移除失效条目，重新添加 `build/WindowLens.app`。 |
| 找不到推理环境或权重 | 在仓库根目录重新执行 `./build.sh`。只需补齐模型时执行 `./scripts/download.sh`。 |
| 检测框遮住了目标 | 切换为「仅框」或「编号」，也可以点眼睛按钮临时隐藏标注。透明窗口和非矩形浮层的遮挡范围可能不准确。 |

**签名策略**　构建脚本默认复用上一版 WindowLens 的开发证书。首次构建或从临时签名迁移时，若已安装 `/Applications/WeChatLens.app`，会优先匹配它的证书，否则尝试选取唯一的 Apple Development 身份。无需安装 WeChatLens。脚本会校验证书、应用标识和上一版的签名要求。验证失败时保留原应用，不回退到临时签名。

## 开发与验证

SwiftUI 和 AppKit 负责选窗、控制面板与标注，Python 进程负责模型加载和推理。只修改 Swift 代码时，运行 `./build.sh --app-only`，再退出并重新打开应用。更多坐标、通信和签名约定见 [AGENTS.md](AGENTS.md)。

| 检查项 | 在项目根目录执行 |
| --- | --- |
| Swift 单元测试，默认跳过需要录屏权限的用例 | `swift test` |
| Python 单元测试 | `.venv/bin/python -m unittest discover -s engine/tests` |
| 用合成界面验证推理，可在末尾追加本地权重路径 | `.venv/bin/python engine/tests/smoke.py` |
| 用真实模型验证临时窗口的采集、移动、实时刷新与停止 | `WINDOWLENS_CAPTURE_TEST=1 WINDOWLENS_LIVE_TEST=1 swift test` |
| 生成英文版 `build/inspector.png` 和 `build/overlay.png`，以及文件名以 `-zh-CN.png` 结尾的中文版图片 | `build/WindowLens.app/Contents/MacOS/WindowLens --self-test` |

窗口测试需要测试进程具备录屏权限。没有权限时用例会跳过。报告问题时请附上 macOS 版本、芯片、模型类型、识别模式和复现步骤。分享截图前请移除个人信息。

## 许可证

WindowLens 源码采用 [GNU AGPL v3.0](LICENSE)。项目使用 [Ultralytics](https://www.ultralytics.com/license)。仓库不包含模型权重，下载的模型、处理器和第三方代码各自遵循上游许可，详见 [OmniParser 模型目录](https://huggingface.co/microsoft/OmniParser-v2.0/tree/main) 和 [Florence-2 许可](https://huggingface.co/microsoft/Florence-2-base/blob/main/LICENSE)。
