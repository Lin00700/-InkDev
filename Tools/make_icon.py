#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""绘制 1024x1024 水墨风 App 图标：宣纸底 + 飞白圆相 + 朱砂印章。"""
import math, os, random
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "InkDev", "Assets.xcassets", "AppIcon.appiconset", "AppIcon.png")
S = 1024
SS = 2  # 超采样倍数

PAPER = (246, 241, 228)
INK = (24, 22, 20)
RED = (176, 58, 46)

random.seed(20261205)


def paper_background(size):
    base = Image.new("RGB", (size, size), PAPER)
    d = ImageDraw.Draw(base)
    # 淡淡的纸纹
    for _ in range(size * 26):
        x = random.uniform(0, size)
        y = random.uniform(0, size)
        l = random.uniform(1, 9)
        alpha = random.randint(6, 22)
        d.line([(x, y), (x + l, y + random.uniform(-1, 1))],
               fill=(210 - alpha, 200 - alpha, 178 - alpha), width=1)
    # 四角晕染
    wash = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    wd = ImageDraw.Draw(wash)
    wd.ellipse([-size * 0.35, -size * 0.30, size * 0.55, size * 0.55], fill=(150, 120, 70, 26))
    wd.ellipse([size * 0.45, size * 0.55, size * 1.35, size * 1.30], fill=(60, 55, 45, 22))
    wash = wash.filter(ImageFilter.GaussianBlur(size * 0.09))
    base = Image.alpha_composite(base.convert("RGBA"), wash).convert("RGB")
    return base


def mountains(size):
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    # 远山：三层淡墨
    layers = [
        (0.72, (70, 68, 60, 26), 0.10),
        (0.80, (55, 52, 46, 34), 0.07),
        (0.88, (40, 38, 34, 44), 0.05),
    ]
    for base_y, color, blur in layers:
        pts = [(0, size)]
        x = 0
        y = size * base_y
        pts.append((0, y))
        while x < size:
            step = size * 0.12
            x += step
            y = size * base_y + math.sin(x / size * 6.0 + base_y * 9) * size * 0.035
            pts.append((x, y))
        pts.append((size, size))
        d.polygon(pts, fill=color)
    layer = layer.filter(ImageFilter.GaussianBlur(size * 0.012))
    return layer


def enso(size):
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx, cy = size * 0.5, size * 0.46
    radius = size * 0.30
    start = 118
    end = 118 + 292
    steps = 1600
    for i in range(steps):
        t = i / (steps - 1)
        angle = math.radians(start + (end - start) * t)
        # 飞白：粗细在中段最厚，两端收笔
        width = size * (0.012 + 0.055 * math.sin(math.pi * min(1.0, t * 1.08)) ** 0.7)
        width *= 0.82 + 0.18 * random.random()
        rr = radius + math.sin(t * 9.3) * size * 0.006
        x = cx + math.cos(angle) * rr
        y = cy + math.sin(angle) * rr
        alpha = int(215 * (0.35 + 0.65 * math.sin(math.pi * min(1.0, t * 1.05))))
        d.ellipse([x - width / 2, y - width / 2, x + width / 2, y + width / 2],
                  fill=(*INK, max(30, min(235, alpha))))
    # 起笔的墨团
    blob = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    bd = ImageDraw.Draw(blob)
    bx = cx + math.cos(math.radians(end)) * radius
    by = cy + math.sin(math.radians(end)) * radius
    bd.ellipse([bx - size * 0.045, by - size * 0.04, bx + size * 0.045, by + size * 0.04],
               fill=(*INK, 210))
    blob = blob.filter(ImageFilter.GaussianBlur(size * 0.006))
    layer = Image.alpha_composite(layer, blob)
    # 飞白：几道纸色细缝斜切过笔画
    for _ in range(6):
        t = random.uniform(0.15, 0.85)
        angle = math.radians(start + (end - start) * t)
        rr = radius
        x = cx + math.cos(angle) * rr
        y = cy + math.sin(angle) * rr
        w = size * random.uniform(0.02, 0.05)
        h = size * random.uniform(0.002, 0.005)
        d.ellipse([x - w / 2, y - h / 2, x + w / 2, y + h / 2],
                  fill=(PAPER[0], PAPER[1], PAPER[2], random.randint(120, 200)))
    # 墨点飞溅
    for _ in range(18):
        angle = math.radians(random.uniform(0, 360))
        rr = radius * random.uniform(1.02, 1.28)
        x = cx + math.cos(angle) * rr
        y = cy + math.sin(angle) * rr
        r = random.uniform(size * 0.002, size * 0.008)
        d.ellipse([x - r, y - r, x + r, y + r], fill=(*INK, random.randint(30, 110)))
    return layer


def seal(size):
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    s = int(size * 0.215)
    pad = int(size * 0.105)
    box = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    bd = ImageDraw.Draw(box)
    bd.rounded_rectangle([0, 0, s - 1, s - 1], radius=int(s * 0.10), fill=(*RED, 235))
    bd.rounded_rectangle([int(s * 0.07), int(s * 0.07), s - int(s * 0.07), s - int(s * 0.07)],
                         radius=int(s * 0.06), outline=(PAPER[0], PAPER[1], PAPER[2], 235),
                         width=max(4, int(s * 0.035)))
    # 印章文字
    font = None
    for path in ["/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
                 "/usr/share/fonts/opentype/unifont/unifont_jp.otf"]:
        if os.path.exists(path):
            try:
                font = ImageFont.truetype(path, int(s * 0.38))
                break
            except Exception:
                continue
    if font:
        for idx, ch in enumerate("墨匠"):
            bbox = bd.textbbox((0, 0), ch, font=font)
            w = bbox[2] - bbox[0]
            h = bbox[3] - bbox[1]
            x = (s - w) / 2 - bbox[0]
            y = (s * 0.06 if idx == 0 else s * 0.50) - bbox[1] + (h * 0.0)
            bd.text((x, y), ch, font=font, fill=(PAPER[0], PAPER[1], PAPER[2], 245))
    box = box.rotate(-9, resample=Image.BICUBIC, expand=True)
    layer.alpha_composite(box, (size - pad - box.width, size - pad - box.height))
    return layer


def main():
    size = S * SS
    img = paper_background(size).convert("RGBA")
    img = Image.alpha_composite(img, mountains(size))
    img = Image.alpha_composite(img, enso(size))
    img = Image.alpha_composite(img, seal(size))
    # 细颗粒
    noise = Image.effect_noise((size, size), 14).convert("L").point(lambda v: 128 + (v - 128) * 0.35)
    grain = Image.merge("RGBA", (noise, noise, noise, Image.new("L", (size, size), 16)))
    img = Image.alpha_composite(img, grain)
    img = img.convert("RGB").resize((S, S), Image.LANCZOS)
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    img.save(OUT, "PNG")
    print("icon:", OUT, img.size)


if __name__ == "__main__":
    main()
