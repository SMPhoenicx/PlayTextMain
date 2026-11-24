"""Placeholder PlayText icon: a speech bubble with a gamepad inside.

Flat, in the house style: the bubble sits on a darker ledge, like the app's
tiles and buttons. Colors are the `Theme+Play.swift` OKLCH tokens, converted
here. Each size is drawn at 4x and downsampled, so small slots stay crisp.

Usage: python3 make_icon.py <out_dir> [--preview]
"""

import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw

SUPERSAMPLE = 4


def oklch(l, c, h):
    """OKLCH -> sRGB 0-255 (Björn Ottosson's OKLab)."""
    a, b = c * math.cos(math.radians(h)), c * math.sin(math.radians(h))
    l_ = l + 0.3963377774 * a + 0.2158037573 * b
    m_ = l - 0.1055613458 * a - 0.0638541728 * b
    s_ = l - 0.0894841775 * a - 1.2914855480 * b
    lc, mc, sc = l_ ** 3, m_ ** 3, s_ ** 3
    rgb = (4.0767416621 * lc - 3.3077115913 * mc + 0.2309699292 * sc,
           -1.2684380046 * lc + 2.6097574011 * mc - 0.3413193965 * sc,
           -0.0041960863 * lc - 0.7034186147 * mc + 1.7076147010 * sc)

    def encode(x):
        x = min(max(x, 0.0), 1.0)
        return 12.92 * x if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055

    return tuple(round(encode(x) * 255) for x in rgb)


# Theme+Play tokens.
BRAND = oklch(0.62, 0.19, 32)
BRAND_LEDGE = oklch(0.50, 0.17, 32)
MARK_DARK = oklch(0.26, 0.03, 275)
MARK_P1 = oklch(0.60, 0.16, 255)
WHITE = oklch(1, 0, 0)
BUBBLE_LEDGE = oklch(0.86, 0.03, 32)
DARK_BACKGROUND = oklch(0.18, 0.015, 275)


def draw_icon(width, height, background=BRAND, ledge=BRAND_LEDGE):
    w, h = width * SUPERSAMPLE, height * SUPERSAMPLE
    img = Image.new("RGB", (w, h), background)
    d = ImageDraw.Draw(img)

    # The bubble: sized from the height so 4:3 and square icons match.
    bh = h * 0.56
    bw = min(bh * 1.36, w * 0.8)
    cx, cy = w / 2, h * 0.47
    left, top = cx - bw / 2, cy - bh / 2
    right, bottom = left + bw, top + bh
    radius = bh * 0.42
    drop = h * 0.035

    def bubble(dy, fill):
        d.rounded_rectangle([left, top + dy, right, bottom + dy], radius=radius, fill=fill)
        # The tail, low on the left, sweeping down and out.
        d.polygon([(left + bw * 0.16, bottom - bh * 0.2 + dy),
                   (left + bw * 0.38, bottom - bh * 0.05 + dy),
                   (left + bw * 0.08, bottom + bh * 0.2 + dy)], fill=fill)

    bubble(drop, ledge)
    bubble(drop * 0.45, BUBBLE_LEDGE)
    bubble(0, WHITE)

    # The gamepad: a body with two grips, centered in the bubble.
    pw = bw * 0.66
    ph = bh * 0.5
    px, py = cx - pw / 2, cy - ph / 2
    body_h = ph * 0.7
    d.rounded_rectangle([px, py, px + pw, py + body_h], radius=body_h / 2, fill=MARK_DARK)
    grip = ph * 0.32
    for gx in (px + pw * 0.2, px + pw * 0.8):
        gy = py + ph - grip
        d.ellipse([gx - grip, gy - grip, gx + grip, gy + grip], fill=MARK_DARK)
    # Fill the gap between the grips under the body's middle.
    d.rectangle([px + pw * 0.2, py + body_h * 0.5, px + pw * 0.8, py + body_h], fill=MARK_DARK)

    # D-pad on the left.
    dx, dy = px + pw * 0.27, py + body_h * 0.5
    arm, thick = ph * 0.2, ph * 0.08
    d.rounded_rectangle([dx - arm, dy - thick, dx + arm, dy + thick], radius=thick * 0.5, fill=WHITE)
    d.rounded_rectangle([dx - thick, dy - arm, dx + thick, dy + arm], radius=thick * 0.5, fill=WHITE)

    # Two buttons on the right, on a diagonal.
    br = ph * 0.1
    for (bx, by, color) in ((px + pw * 0.69, py + body_h * 0.62, BRAND),
                            (px + pw * 0.81, py + body_h * 0.38, MARK_P1)):
        d.ellipse([bx - br, by - br, bx + br, by + br], fill=color)

    return img.resize((width, height), Image.LANCZOS)


# (filename, pixel width, pixel height) for each slot in the stickers icon set.
MESSAGES_SLOTS = [
    ("icon-29@2x.png", 58, 58), ("icon-29@3x.png", 87, 87),
    ("icon-60x45@2x.png", 120, 90), ("icon-60x45@3x.png", 180, 135),
    ("icon-67x50@2x.png", 134, 100), ("icon-74x55@2x.png", 148, 110),
    ("icon-27x20@2x.png", 54, 40), ("icon-27x20@3x.png", 81, 60),
    ("icon-32x24@2x.png", 64, 48), ("icon-32x24@3x.png", 96, 72),
    ("icon-1024x768.png", 1024, 768), ("icon-1024.png", 1024, 1024),
]


def main():
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for name, pw, ph in MESSAGES_SLOTS:
        draw_icon(pw, ph).save(out / name)
    # The container app's icon: any, dark and tinted appearances.
    draw_icon(1024, 1024).save(out / "app-any.png")
    draw_icon(1024, 1024, background=DARK_BACKGROUND, ledge=oklch(0.12, 0.01, 275)).save(out / "app-dark.png")
    draw_icon(1024, 1024, background=(0, 0, 0), ledge=(0, 0, 0)).convert("L").save(out / "app-tinted.png")

    if "--preview" in sys.argv:
        # Every Messages size on one sheet, at actual pixel size, for review.
        sheet = Image.new("RGB", (1400, 420), (40, 40, 48))
        x = 10
        for name, pw, ph in MESSAGES_SLOTS[:-2]:
            sheet.paste(Image.open(out / name), (x, 10))
            x += pw + 10
        sheet.paste(Image.open(out / "icon-1024x768.png").resize((400, 300)), (10, 110))
        sheet.paste(Image.open(out / "app-dark.png").resize((300, 300)), (420, 110))
        sheet.paste(Image.open(out / "app-tinted.png").convert("RGB").resize((300, 300)), (730, 110))
        sheet.save(out / "preview.png")


if __name__ == "__main__":
    main()
