import gc
import math
from pathlib import Path

import numpy as np
import torch
from PIL import Image
from torchvision.ops import nms

ROOT = Path(__file__).resolve().parents[1]
MODELS = ROOT / "models"
SIZE = 1280


def detection(xyxy, score, label, size):
    width, height = size
    if not all(map(math.isfinite, [*xyxy, score])):
        return None
    x1, y1, x2, y2 = (min(max(v / edge, 0), 1)
                      for v, edge in zip(xyxy, (width, height, width, height)))
    if x2 <= x1 or y2 <= y1:
        return None
    return dict(x=x1, y=y1, w=x2 - x1, h=y2 - y1, score=score, label=label)


def decode(heads, size, threshold):
    scale = SIZE / max(size)
    boxes, scores = [], []
    for step, logits, distances in zip((8, 16, 32), heads[::2], heads[1::2], strict=True):
        prob = logits[0, 0].float().cpu().sigmoid()
        row, col = torch.where(prob >= threshold)
        left, top, right, bottom = distances[0].float().cpu()[:, row, col]
        cx, cy = col + 0.5, row + 0.5
        boxes.append(torch.stack((cx - left, cy - top, cx + right, cy + bottom), 1)
                     * (step / scale))
        scores.append(prob[row, col])
    boxes, scores = torch.cat(boxes), torch.cat(scores)
    result = []
    for i in nms(boxes, scores, 0.45):
        item = detection(boxes[i].tolist(), scores[i].item(), "Icon", size)
        if item:
            result.append(item)
    return result


class OmniDetector:
    def __init__(self, device):
        self.device = device
        self.model = torch.jit.load(str(MODELS / "icon_detect_v3/model.pt"),
                                    map_location="cpu").eval().to(device)

    def __call__(self, image, threshold):
        scale = SIZE / max(image.size)
        resized = image.resize(tuple(round(v * scale) for v in image.size), Image.Resampling.BILINEAR)
        canvas = Image.new("RGB", (SIZE, SIZE), (114, 114, 114))
        canvas.paste(resized)
        pixels = torch.from_numpy(np.array(canvas)).permute(2, 0, 1)[None]
        heads = self.model(pixels.to(self.device, torch.float32) / 255)
        return decode(heads, image.size, threshold)


class ModelError(ValueError):
    def __init__(self, code, message):
        super().__init__(message)
        self.code = code


class UltralyticsDetector:
    def __init__(self, path, device):
        if not Path(path).is_file() or Path(path).suffix.lower() != ".pt":
            raise ModelError("missing_weights", "Local .pt file not found. Add the model again.")
        from ultralytics import YOLO
        self.device = device
        self.model = YOLO(path)
        if self.model.task != "detect":
            raise ModelError("unsupported_model", "Only Ultralytics object detection models are supported.")

    def __call__(self, image, threshold):
        result = self.model.predict(image, imgsz=SIZE, conf=threshold, iou=0.45,
                                    device=self.device, verbose=False)[0]
        items = []
        for x1, y1, x2, y2, score, cls in result.boxes.data.cpu().tolist():
            item = detection((x1, y1, x2, y2), score, result.names[int(cls)], image.size)
            if item:
                items.append(item)
        return sorted(items, key=lambda d: -d["score"])


def crop(image, item):
    width, height = image.size
    x, y, w, h = (item[k] for k in "xywh")
    rect = (int(x * width), int(y * height), math.ceil((x + w) * width),
            math.ceil((y + h) * height))
    return image.crop(rect).resize((64, 64), Image.Resampling.BILINEAR)


class Captioner:
    def __init__(self, device):
        from models.florence.modeling_florence2 import Florence2ForConditionalGeneration
        from models.florence.processing_florence2 import Florence2Processor
        self.processor = Florence2Processor.from_pretrained(MODELS / "florence", local_files_only=True)
        self.model = Florence2ForConditionalGeneration.from_pretrained(
            MODELS / "icon_caption", local_files_only=True, attn_implementation="eager"
        ).eval().to(device)
        self.device = device

    def __call__(self, images):
        inputs = self.processor(images=images, text=["<CAPTION>"] * len(images),
                                return_tensors="pt", do_resize=False).to(self.device)
        output = self.model.generate(input_ids=inputs.input_ids, pixel_values=inputs.pixel_values,
                                     max_new_tokens=20, num_beams=1, early_stopping=False, do_sample=False)
        return [s.strip() for s in self.processor.batch_decode(output, skip_special_tokens=True)]


class Pipeline:
    def __init__(self, device):
        self.device = device
        self.detector = self.captioner = self.key = None

    def use_cpu(self):
        self.detector = self.captioner = self.key = None
        self.device = "cpu"
        gc.collect()
        torch.mps.empty_cache()

    def detect(self, image, model, threshold):
        if self.key != model:
            self.detector = self.captioner = self.key = None
            gc.collect()
            self.detector = (OmniDetector(self.device) if model == "omni"
                             else UltralyticsDetector(model, self.device))
            self.key = model
        return self.detector(image, threshold)

    def captions(self, image, items, limit, proceed=None):
        count = min(len(items), limit) if limit else len(items)
        for start in range(0, count, 8):
            if proceed is not None and not proceed():
                break
            if not self.captioner:
                self.captioner = Captioner(self.device)
            samples = [crop(image, item) for item in items[start:min(start + 8, count)]]
            yield start, self.captioner(samples)
