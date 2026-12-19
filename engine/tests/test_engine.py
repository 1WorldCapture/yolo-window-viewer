import unittest

import torch
from PIL import Image

from engine.inference import crop, decode, detection, ModelError, Pipeline, UltralyticsDetector


class EngineTests(unittest.TestCase):
    def test_missing_model_returns_localizable_code(self):
        with self.assertRaises(ModelError) as caught:
            UltralyticsDetector("", "cpu")
        self.assertEqual(caught.exception.code, "missing_weights")

    def test_decode_and_suppress(self):
        outputs = []
        for stride in (8, 16, 32):
            n = 1280 // stride
            outputs += [torch.full((1, 1, n, n), -30.), torch.zeros(1, 4, n, n)]
        for col in (12, 13):
            outputs[0][0, 0, 7, col] = 16 - col
            outputs[1][0, :, 7, col] = torch.tensor([col - 10, 5, 20 - col, 5])
        results = decode(outputs, (640, 320), 0.05)
        self.assertEqual(len(results), 1)
        self.assertEqual(results[0]["label"], "Icon")
        self.assertAlmostEqual(results[0]["x"], 42 / 640)
        self.assertAlmostEqual(results[0]["y"], 10 / 320)
        self.assertAlmostEqual(results[0]["h"], 40 / 320)
        self.assertAlmostEqual(results[0]["w"], 40 / 640)
        self.assertEqual(decode(outputs, (640, 320), 0.999), [])

    def test_clip_and_reject_padding(self):
        self.assertIsNone(detection([1, 80, 20, 120], 1, "", (100, 50)))
        self.assertIsNone(detection([0, 0, float("nan"), 23], 1, "", (100, 50)))
        item = detection([-1, 10, 120, 55], 1, "", (100, 50))
        self.assertEqual([item[k] for k in "xywh"], [0, 0.2, 1, 0.8])
        self.assertEqual(crop(Image.new("RGB", (100, 50)), item).size, (64, 64))

    def test_superseded_caption_batches(self):
        pipeline = Pipeline("cpu")
        image = Image.new("RGB", (20, 20))
        items = [detection([1, 1, 10, 10], 1, "", image.size)] * 20
        self.assertEqual(list(pipeline.captions(image, items, 0, lambda: False)), [])
        self.assertIsNone(pipeline.captioner)
        pipeline.captioner = lambda batch: ["button"] * len(batch)
        proceed = iter([True, False])
        self.assertEqual(list(pipeline.captions(image, items, 0, lambda: next(proceed))),
                         [(0, ["button"] * 8)])

    def test_caption_order_and_limit(self):
        image = Image.new("RGB", (20, 20))
        items = [detection([0, 0, 10, 10], 1, "", image.size)] * 17
        pipeline = Pipeline("cpu")
        pipeline.captioner = lambda batch: ["button"] * len(batch)
        for limit, expected in [(10, [(0, 8), (8, 2)]), (0, [(0, 8), (8, 8), (16, 1)])]:
            batches = pipeline.captions(image, items, limit)
            self.assertEqual([(start, len(text)) for start, text in batches], expected)


if __name__ == "__main__":
    unittest.main()
