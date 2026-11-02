#!/usr/bin/env python3
"""Draw the Bunon Context app icon and build an .icns.

Modern macOS (26+) renders legacy icns artwork inside its own rounded tile, so the
artwork is drawn full-bleed with a corner radius that matches the system tile
instead of an inset squircle with baked-in shadow.
"""
import os
import shutil
import subprocess

from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
RADIUS = 230  # ~22.5%, matches the macOS 26 icon tile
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


def pointer_polygon(x, y, scale):
    # Classic arrow cursor, drawn in a 62x104 design box.
    points = [
        (0, 0), (0, 78), (17, 61), (27, 86), (40, 80), (30, 56), (47, 54),
    ]
    return [(x + px * scale, y + py * scale) for px, py in points]


def main():
    top = (125, 108, 255)
    bottom = (66, 55, 202)
    canvas = gradient(SIZE, top, bottom).convert("RGBA")

    # Glyph layer, drawn at the old coordinates then scaled up about the centre.
    glyph = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(glyph)
    bars = [(232, 318, 470, 62), (232, 412, 392, 62), (232, 506, 300, 62)]
    for x, y, w, h in bars:
        draw.rounded_rectangle((x, y, x + w, y + h), radius=h // 2, fill=(255, 255, 255, 240))

    points = pointer_polygon(596, 470, 3.55)
    ImageDraw.Draw(glyph).polygon(points, fill=(255, 255, 255, 255))

    glyph_scale = 1.13
    big = int(SIZE * glyph_scale)
    glyph = glyph.resize((big, big), Image.LANCZOS)
    ox = (SIZE - big) // 2
    oy = ox - 14
    canvas.alpha_composite(glyph, (ox, oy))

    # Corner radius applied last so the gradient stays edge-to-edge.
    mask = Image.new("L", (SIZE, SIZE), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, SIZE, SIZE), radius=RADIUS, fill=255)
    canvas.putalpha(mask)

    iconset = os.path.join(OUT, "AppIcon.iconset")
    shutil.rmtree(iconset, ignore_errors=True)
    os.makedirs(iconset, exist_ok=True)
    for s in [16, 32, 64, 128, 256, 512, 1024]:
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
