"""对合成界面执行本地模型集成测试。"""
import io
import json
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


def fixture():
    image = Image.new("RGB", (900, 540), "white")
    draw = ImageDraw.Draw(image)
    font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", 20)
    draw.rectangle((0, 0, 900, 65), "#f2f3f5")
    for x, color in zip((26, 52, 78), ("#fe615a", "#fabf36", "#26c942")):
        draw.ellipse((x-8, 25, x+8, 41), color)
    draw.rounded_rectangle((210, 12, 750, 52), 12, "white", "#cccccc")
    draw.ellipse((225, 22, 240, 37), outline="black", width=2)
    draw.line((238, 35, 245, 42), "black", 3)
    draw.text((255, 20), "Search", "#90929a", font)
    for x in (802, 854):
        draw.line((x-12, 32, x+12, 32), "black", 3)
        draw.line((x, 20, x, 44), "black", 3)
    draw.text((65, 140), "Select your workspace", "#14142a", font)
    for row, title in enumerate(["Documents", "Favorites", "Downloads"]):
        y = 190 + row * 60
        draw.rounded_rectangle((65, y, 800, y+48), 8, "#f6f7fc")
        draw.rectangle((85, y+14, 110, y+34), "#21a7f7")
        draw.text((125, y+12), title, "black", font)
    draw.rounded_rectangle((650, 440, 800, 488), 12, "#2b64ef")
    draw.text((680, 452), "Continue", "white", font)
    buf = io.BytesIO()
    image.save(buf, "PNG")
    return buf.getvalue()


def run():
    data = fixture()
    with subprocess.Popen([sys.executable, "-m", "engine.worker"], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as proc:
        for model in ["omni", *sys.argv[1:]]:
            header = dict(length=len(data), model=model, caption=model=="omni", limit=4, threshold=0.05)
            proc.stdin.write(json.dumps(header).encode() + b"\n" + data)
            proc.stdin.flush()
            items = captions = None
            while True:
                line = proc.stdout.readline()
                assert line, "推理服务意外退出"
                event = json.loads(line)
                print(str(event)[:500], flush=True)
                assert "error" not in event
                if "items" in event:
                    items = event["items"]
                if "captions" in event:
                    captions = event["captions"]
                if event.get("done"):
                    break
            assert items is not None
            if model == "omni":
                assert items and captions and all(captions)
            print(model, len(items), "OK", flush=True)
        proc.stdin.close()


if __name__ == "__main__":
    run()
