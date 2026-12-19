import io
import json
import os
import sys
import time
import traceback

# Keep third-party logs out of the protocol stream, including native stdout.
output = os.fdopen(os.dup(1), "w", encoding="utf-8", buffering=1)
os.dup2(2, 1)
os.environ.update(HF_HUB_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1",
                  YOLO_OFFLINE="true", YOLO_AUTOINSTALL="false",
                  PYTORCH_ENABLE_MPS_FALLBACK="1", TOKENIZERS_PARALLELISM="false")

import torch
from PIL import Image
from engine.inference import ModelError, Pipeline


def send(**fields):
    print(json.dumps(fields, ensure_ascii=False, allow_nan=False), file=output)


def continue_captions():
    send(ready=True)
    return sys.stdin.buffer.read(1) == b"\x01"


@torch.inference_mode()
def process(pipe, request, data):
    image = Image.open(io.BytesIO(data)).convert("RGB")
    start = time.perf_counter()
    try:
        items = pipe.detect(image, request["model"], request["threshold"])
    except (RuntimeError, NotImplementedError) as error:
        if pipe.device != "mps" or "mps" not in str(error).lower():
            raise
        pipe.use_cpu()
        items = pipe.detect(image, request["model"], request["threshold"])
    elapsed = round((time.perf_counter() - start) * 1000)
    send(items=items, ms=elapsed, device=pipe.device)
    if items and request["caption"]:
        proceed = continue_captions if request.get("paced") else None
        for offset, captions in pipe.captions(image, items, request["limit"], proceed):
            send(offset=offset, captions=captions)
    send(done=True, ms=round((time.perf_counter() - start) * 1000))


def main():
    torch.set_num_threads(min(6, os.cpu_count() or 1))
    device = os.getenv("LENS_DEVICE", "mps" if torch.backends.mps.is_available() else "cpu")
    pipeline = Pipeline(device)
    stream = sys.stdin.buffer
    while line := stream.readline():
        header = json.loads(line)
        data = stream.read(header["length"])
        if len(data) != header["length"]:
            return
        try:
            process(pipeline, header, data)
        except ModelError as error:
            send(code=error.code, error=str(error))
        except Exception as error:
            traceback.print_exc()
            send(error=str(error)[:400] or type(error).__name__)
        finally:
            del data


if __name__ == "__main__":
    main()
