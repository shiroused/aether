#!/usr/bin/env python3
import os
from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = os.path.join("Prefs", "Resources")
os.makedirs(OUT_DIR, exist_ok=True)


def render_icon(size: int) -> Image.Image:
    canvas_size = 512
    img = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    px = img.load()

    c1 = (18, 22, 48)
    c2 = (108, 92, 231)
    c3 = (0, 210, 255)

    for y in range(canvas_size):
        for x in range(canvas_size):
            t = (x + y) / (2.0 * canvas_size)
            if t < 0.55:
                k = t / 0.55
                r = int(c1[0] + (c2[0] - c1[0]) * k)
                g = int(c1[1] + (c2[1] - c1[1]) * k)
                b = int(c1[2] + (c2[2] - c1[2]) * k)
            else:
                k = (t - 0.55) / 0.45
                r = int(c2[0] + (c3[0] - c2[0]) * k)
                g = int(c2[1] + (c3[1] - c2[1]) * k)
                b = int(c2[2] + (c3[2] - c2[2]) * k)
            px[x, y] = (r, g, b, 255)

    mask = Image.new("L", (canvas_size, canvas_size), 0)
    mdraw = ImageDraw.Draw(mask)
    mdraw.rounded_rectangle([(0, 0), (canvas_size - 1, canvas_size - 1)], radius=112, fill=255)
    img.putalpha(mask)

    glow = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    gdraw = ImageDraw.Draw(glow)
    cx, cy = canvas_size // 2, canvas_size // 2
    outer = [(cx, 96), (404, cy), (cx, 416), (108, cy)]
    gdraw.polygon(outer, fill=(0, 224, 255, 110))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=36))
    img = Image.alpha_composite(img, glow)

    overlay = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)
    draw.line(outer + [outer[0]], fill=(255, 255, 255, 235), width=22, joint="curve")

    inner_top = [(cx, 152), (344, cy), (cx, 304), (168, cy)]
    draw.polygon(inner_top, fill=(255, 255, 255, 225))

    inner_bot = [(168, cy), (cx, 304), (344, cy), (cx, 368)]
    draw.polygon(inner_bot, fill=(190, 245, 255, 150))

    r_dot = 18
    draw.ellipse([(cx - r_dot, cy - r_dot - 16), (cx + r_dot, cy + r_dot - 16)], fill=(108, 92, 231, 255))

    img = Image.alpha_composite(img, overlay)
    return img.resize((size, size), Image.Resampling.LANCZOS)


if __name__ == "__main__":
    for name, dim in {"icon.png": 29, "icon@2x.png": 58, "icon@3x.png": 87}.items():
        path = os.path.join(OUT_DIR, name)
        render_icon(dim).save(path, "PNG")
        print(f"Generated {path} ({dim}x{dim})")
