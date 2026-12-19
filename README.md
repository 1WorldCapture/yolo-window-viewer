# WindowLens

**English** | [简体中文](README.zh-CN.md)

**See what your model detects directly on a macOS window.** Pick a window and load a local YOLO model. WindowLens draws bounding boxes over the original interface and lets clicks and scrolls pass through, so you can spot missed objects, false positives, and misplaced boxes as you use the app.

WindowLens includes adapters for [OmniParser](https://huggingface.co/microsoft/OmniParser-v2.0/tree/main) `icon_detect_v3` and `icon_caption`. Inspect an entire window or a selected region, follow changes live, or compare models on the same screenshot. Capture and inference run locally.

<p align="center">
  <img src="docs/images/inspector.png" width="310" alt="WindowLens panel with window selection, live detection, model, and confidence controls">
  <img src="docs/images/overlay.png" width="310" alt="OmniParser predictions over the same panel, with bounding boxes, icon captions, and detection scores">
</p>

The app’s self-test produced both images. The left shows the control panel. The right shows the model’s predictions on that same image. Percentages measure detection confidence. An icon caption can be wrong even when the box is accurate.

[Build from source](#build-from-source) · [First detection](#first-detection) · [Live detection](#live-detection) · [Compare models](#compare-models) · [Development and testing](#development-and-testing)

## Build from source

WindowLens targets **Apple silicon Macs running macOS 14.4 or later**. You’ll need the following tools and signing credentials.

- Xcode and its command line tools. Run `xcode-select -p` to check the active developer directory.
- [uv](https://docs.astral.sh/uv/getting-started/installation/) to set up Python 3.12 and install the dependencies pinned in `uv.lock`.
- A valid **Apple Development** signing identity in your login keychain. You can manage development certificates in Xcode’s account settings.

Check which signing identities are available on your Mac.

```bash
security find-identity -v -p codesigning
```

If you have one valid Apple Development identity, clone the repository and build the app.

```bash
git clone https://github.com/1WorldCapture/yolo-window-viewer.git
cd yolo-window-viewer
./build.sh
open build/WindowLens.app
```

If you have multiple identities, replace the build command with `SIGN_IDENTITY="<certificate SHA-1 fingerprint>" ./build.sh`.

The first build needs an internet connection. In addition to Python dependencies, it downloads about 1.37 GB of models, processors, and supporting code from Hugging Face. The download script pins upstream revisions and verifies each file against the [SHA-256 manifest](scripts/models.sha256). Once setup is complete, you can run inference offline.

> **Keep the app in `build/WindowLens.app`.** WindowLens looks two directories above the app bundle for `.venv/`, `engine/`, and `models/`. Moving the app alone to Applications breaks that lookup.

## First detection

WindowLens starts in English. Click the globe on the panel or choose **Language** from the viewfinder menu in the macOS menu bar to switch between English and Simplified Chinese. WindowLens remembers your choice. You can switch during live detection without clearing results. Model captions and custom class names stay in their original language. System dialogs follow your macOS settings.

1. Under **Target window**, click **Choose a window** and select a window on the current desktop. Use its size and window ID to distinguish windows with the same title. Grant WindowLens screen recording access when prompted. If macOS asks you to restart the app, quit from the viewfinder icon in the menu bar and reopen it.
2. WindowLens detects objects across the full window by default. To focus on a toolbar or chat area, click **Select region** and drag a rectangle. Right-click to cancel or click **Use full window** to clear the selection. Drag the six dots on the left to move the floating panel.
3. Select the built-in OmniParser detector and click **Detect**. The first run loads the model. Boxes appear first, followed by batches of icon captions in descending order of detection confidence.
4. Adjust **Confidence** or switch between **Boxes only**, **Numbers**, and **Names and scores**. These controls update the existing results without rerunning inference. Hover over a result to isolate its box when labels overlap.

Manual mode captures a frame when you click **Detect**. Boxes follow the window when you move it and clear when you resize it. After scrolling or switching pages, run detection again or turn on live detection.

## Live detection

Turn on **Live detection** to monitor the selected window. WindowLens checks up to five frames per second and runs inference only when pixels in the detection region change. The actual update rate depends on your hardware, model, and icon count.

- **While scrolling**, WindowLens keeps only the newest pending frame. Once the view settles for about 350 ms, it starts generating icon captions in batches. If you only need boxes, turn off **Icon captions** before starting.
- **When you resize the window**, capture resumes with the same relative selection. Minimizing or closing the window or switching away from its desktop stops live detection.
- **When you collapse the panel**, detection continues. The eye button only hides or shows the overlay. Click **Stop** or turn off the live switch to stop capture and clear the results. Stop before changing the window, region, or model.

Blinking carets, clocks, videos, and animations can trigger updates. Select a smaller region to exclude unrelated motion.

## Compare models

| Model | How to select it | Output |
| --- | --- | --- |
| OmniParser `icon_detect_v3` | Choose the built-in detector | Interactive regions detected by YOLOv9-E, with confidence scores |
| OmniParser `icon_caption` | Enable **Icon captions** with the built-in detector | [Florence-2](https://huggingface.co/microsoft/Florence-2-base) describes the image inside each candidate box, usually in English |
| Local Ultralytics detector | Click **Add model** and select a `.pt` file | Class names from the weights, bounding boxes, and confidence scores |

**Only load weights you trust.** Loading a `.pt` file can execute code. The importer supports Ultralytics object detection models. It does not support arbitrary TorchScript modules, classifiers, or segmentation models. The built-in `icon_detect_v3` adapter has its own TorchScript decoder. Icon captioning does not include OCR.

### Run two models on the same frame

1. Turn off live detection. Run model A manually and inspect its boxes and elapsed time.
2. Enable **Reuse screenshot**, switch to model B, and click **Detect** again. Both runs use the same screenshot and region. The panel shows the latest results, so keep the window contents unchanged while comparing the overlay with the original view.
3. Clear **Reuse screenshot** to capture a fresh frame on the next run. Turning on live detection also disables screenshot reuse.

The detector retains candidates with at least 5% confidence. You can adjust the display threshold separately. Timings include initial model loading and any enabled captioning. Live mode also includes the wait for the view to settle. Timings exclude capture and process startup. For a speed comparison, warm up each model and use the same caption settings.

## Privacy and troubleshooting

WindowLens uses ScreenCaptureKit to capture the selected window and passes images in memory to a local Python process through a pipe. During normal use, the app does not save or upload screenshots. It stores your language, model paths, and most recent model selection in local preferences. Removing a model from the list leaves the weights on disk. The explicit app self-test below saves a panel preview and an annotated image for each language.

| Symptom | What to try |
| --- | --- |
| The target window is missing | Restore it on the current desktop and reopen the window picker. Protected content, menus, and separate child windows may be unavailable. |
| macOS requests screen recording access again after an update | Launch the signed app from the project directory. If you previously used an ad hoc build, quit WindowLens, remove the stale entry under System Settings → Privacy & Security → Screen & System Audio Recording, and add `build/WindowLens.app` again. |
| The Python environment or weights are missing | Run `./build.sh` from the repository root. If only model files are missing, run `./scripts/download.sh`. |
| Labels obscure the controls | Select **Boxes only** or **Numbers**, or click the eye button to hide the overlay. Transparent windows and irregularly shaped panels can affect how WindowLens handles overlapping windows. |

### Code signing

The build script reuses the development certificate from the previous WindowLens build by default. On a first build or when migrating from an ad hoc signature, it looks for a matching certificate from `/Applications/WeChatLens.app` if present. Otherwise, it tries to select a single Apple Development identity. WeChatLens is optional.

Before replacing the app, the script verifies the certificate, bundle identifier, and the previous signed build’s designated requirement. If verification fails, it keeps the existing app and stops without falling back to ad hoc signing.

## Development and testing

SwiftUI and AppKit handle window selection, the control panel, and the overlay. A Python process loads models and runs inference. For Swift-only changes, run `./build.sh --app-only`, then quit and reopen WindowLens. See [AGENTS.md](AGENTS.md) (in Chinese) for coordinate conventions, the worker protocol, and signing rules.

| Check | Run from the repository root |
| --- | --- |
| Swift unit tests, skipping screen capture tests by default | `swift test` |
| Python unit tests | `.venv/bin/python -m unittest discover -s engine/tests` |
| Run inference on a synthetic interface. Optionally append local weight paths. | `.venv/bin/python engine/tests/smoke.py` |
| Test capture, movement, live updates, and stopping with temporary windows and real model weights | `WINDOWLENS_CAPTURE_TEST=1 WINDOWLENS_LIVE_TEST=1 swift test` |
| Render `build/inspector.png` and `build/overlay.png` in English and a second pair with the `-zh-CN.png` suffix in Simplified Chinese | `build/WindowLens.app/Contents/MacOS/WindowLens --self-test` |

Window tests skip automatically if the test process lacks screen recording permission. When reporting an issue, include your macOS version, chip, model type, detection mode, and steps to reproduce. Remove personal information from screenshots before sharing them.

## License

WindowLens source code is licensed under the [GNU AGPL v3.0](LICENSE). The project uses [Ultralytics](https://www.ultralytics.com/license). Model weights are downloaded separately. Models, processors, and third-party code retain their upstream licenses. See the [OmniParser model files](https://huggingface.co/microsoft/OmniParser-v2.0/tree/main) and the [Florence-2 license](https://huggingface.co/microsoft/Florence-2-base/blob/main/LICENSE).
