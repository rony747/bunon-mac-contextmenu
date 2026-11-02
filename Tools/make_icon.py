#!/usr/bin/env python3
"""Draw the Bunon Context app icon and build an .icns."""
import math
import os
import shutil
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
OUT = os.path.join(os.path.dirname(__file__), "..", "Sources", "Resources")


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def gradient(size, top, bottom):
    img = Image.new("RGB", (size, size))
    px = img.load()
    for y in range(size):
        t = y / (size - 1)
        color = lerp(top, bottom, t)
        for x in range(size):
            px[x, y] = color
    return img


def rounded_mask(size, inset, radius):
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((inset, inset, size - inset, size - inset), radius=radius, fill=255)
    return mask


def pointer_polygon(x, y, scale):
    # Classic arrow cursor, drawn in a 62x104 design box.
    points = [
        (0, 0), (0, 78), (17, 61), (27, 86), (40, 80), (30, 56), (47, 54),
    ]
    return [(x + px * scale, y + py * scale) for px, py in points]


def main():
    top = (124, 108, 255)
    bottom = (67, 56, 202)
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))

    # Soft shadow under the tile.
    shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    shadow_draw = ImageDraw.Draw(shadow)
    shadow_draw.rounded_rectangle((70, 80, SIZE - 70, SIZE - 60), radius=215, fill=(20, 14, 60, 110))
    shadow = shadow.filter(ImageFilter.GaussianBlur(26))
    canvas.alpha_composite(shadow)

    gradient_img = gradient(SIZE, top, bottom).convert("RGBA")
    mask = rounded_mask(SIZE, 62, Math_radius := 210)
    canvas.paste(gradient_img, (0, 0), mask)

    draw = ImageDraw.Draw(canvas)
    # Menubar bars.
    bars = [(232, 318, 470, 62), (232, 412, 392, 62), (232, 506, 300, 62)]
    for x, y, w, h in bars:
        draw.rounded_rectangle((x, y, x + w, y + h), radius=h // 2, fill=(255, 255, 255, 236))

    # Pointer with a soft shadow.
    points = pointer_polygon(596, 470, 3.55)
    pointer_shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    ImageDraw.Draw(pointer_shadow).polygon([(x + 8, y + 14) for x, y in points], fill=(25, 15, 70, 120))
    pointer_shadow = pointer_shadow.filter(ImageFilter.GaussianBlur(14))
    canvas.alpha_composite(pointer_shadow)
    ImageDraw.Draw(canvas).polygon(points, fill=(255, 255, 255, 255))

    iconset = os.path.join(OUT, "AppIcon.iconset")
    shutil.rmtree(iconset, ignore_errors=True)
    os.makedirs(iconset, exist_ok=True)
    sizes = [16, 32, 64, 128, 256, 512, 1024]
    for s in sizes:
        resized = canvas.resize((s, s), Image.LANCZOS)
        if s <= 512:
            resized.save(os.path.join(iconset, f"icon_{s}x{s}.png"))
        if s >= 32:
            resized.save(os.path.join(iconset, f"icon_{s // 2}x{s // 2}@2x.png"))

    icns = os.path.join(OUT, "AppIcon.icns")
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", icns], check=True)
    canvas.save(os.path.join(OUT, "AppIcon-1024.png"))
    print("wrote", icns)


if __name__ == "__main__":
    main()
