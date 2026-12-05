"""Generate the owned category illustrations used as image fallbacks.

Every illustration is drawn from primitives, so the app owns the artwork outright
(no stock licence, no publisher image). One visual system for all categories:
dark base, category accent, two translucent rings, a diagonal band and a white
geometric motif. 1200x1200 so `BoxFit.cover` can crop it for every surface
(hero 3:2, card 16:9, grid 4:5, square).

Run with any Pillow-equipped Python:

    python tools/generate_category_art.py
"""

from __future__ import annotations

import math
import pathlib

from PIL import Image, ImageDraw

SIZE = 1200
SS = 4  # supersampling factor
W = SIZE * SS
OUT = pathlib.Path("assets/seed/images/categories")

# id -> (accent, background bottom)
CATEGORIES: dict[str, tuple[str, str]] = {
    "top": ("#3D6BFF", "#0B1220"),
    "politics": ("#C9A227", "#141018"),
    "business": ("#2E9E6B", "#0A1512"),
    "cars": ("#7C8CA0", "#0D1218"),
    "music": ("#D94F8A", "#150C14"),
    "culture": ("#B05CE0", "#120C18"),
    "sports": ("#1E88E5", "#0A111C"),
    "health": ("#E5484D", "#170C0E"),
    "tech": ("#7C5CFF", "#0C0E1A"),
    "education": ("#F2A93B", "#171208"),
    "world": ("#19A7A0", "#08161A"),
}


def hex_rgb(value: str) -> tuple[int, int, int]:
    value = value.lstrip("#")
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]


def mix(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))  # type: ignore[return-value]


def gradient(accent: tuple[int, int, int]) -> Image.Image:
    img = Image.new("RGBA", (W, W))
    draw = ImageDraw.Draw(img)
    top = (9, 13, 24)
    bottom = mix(accent, (5, 8, 14), 0.72)
    for y in range(W):
        draw.line([(0, y), (W, y)], fill=(*mix(top, bottom, y / (W - 1)), 255))
    return img


def layer() -> tuple[Image.Image, ImageDraw.ImageDraw]:
    img = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)


def band(base: Image.Image, accent: tuple[int, int, int]) -> Image.Image:
    img, draw = layer()
    color = (*mix(accent, (255, 255, 255), 0.15), 26)
    draw.polygon(
        [(0, W * 0.74), (W, W * 0.52), (W, W * 0.63), (0, W * 0.85)],
        fill=color,
    )
    return Image.alpha_composite(base, img)


def rings(base: Image.Image, accent: tuple[int, int, int]) -> Image.Image:
    img, draw = layer()
    glow = mix(accent, (255, 255, 255), 0.25)
    for cx, cy, r, width, alpha in (
        (W * 0.86, W * 0.16, W * 0.46, 26, 120),
        (W * 0.86, W * 0.16, W * 0.60, 18, 70),
        (W * 0.10, W * 0.96, W * 0.34, 22, 60),
    ):
        draw.ellipse([cx - r, cy - r, cx + r, cy + r], outline=(*glow, alpha), width=width)
    return Image.alpha_composite(base, img)


def motif(category: str) -> Image.Image:
    return _motif_layer(category)


def _motif_layer(category: str) -> Image.Image:
    img, draw = layer()
    cx, cy = W * 0.5, W * 0.47
    s = W * 0.26
    white = (242, 246, 252, 235)
    soft = (242, 246, 252, 120)
    line = max(6, int(W * 0.006))

    if category == "top":
        for i, dy in enumerate((-1.15, -0.35, 0.45)):
            x0, x1 = cx - s * (1.25 - i * 0.12), cx + s * (1.25 - i * 0.12)
            y0 = cy + s * dy
            draw.rounded_rectangle(
                [x0, y0, x1, y0 + s * 0.42],
                radius=s * 0.18,
                outline=white if i == 0 else soft,
                width=line,
            )
    elif category == "politics":
        draw.polygon(
            [(cx - s * 1.25, cy - s * 0.75), (cx, cy - s * 1.5), (cx + s * 1.25, cy - s * 0.75)],
            outline=white,
            width=line,
        )
        for i in range(4):
            x = cx - s * 0.95 + i * s * 0.63
            draw.line([(x, cy - s * 0.62), (x, cy + s * 0.85)], fill=white, width=line)
        draw.line([(cx - s * 1.2, cy + s * 1.02), (cx + s * 1.2, cy + s * 1.02)], fill=white, width=line)
    elif category == "business":
        heights = (0.5, 0.95, 0.72, 1.3)
        for i, h in enumerate(heights):
            x0 = cx - s * 1.05 + i * s * 0.56
            draw.rectangle([x0, cy + s * 1.05 - s * h, x0 + s * 0.36, cy + s * 1.05], outline=white, width=line)
        draw.line(
            [
                (cx - s * 1.05, cy + s * 0.45),
                (cx - s * 0.4, cy - s * 0.05),
                (cx + s * 0.3, cy + s * 0.15),
                (cx + s * 1.05, cy - s * 1.05),
            ],
            fill=white,
            width=line,
        )
        draw.polygon(
            [(cx + s * 1.05, cy - s * 1.05), (cx + s * 0.62, cy - s * 1.0), (cx + s * 0.98, cy - s * 0.62)],
            fill=white,
        )
    elif category == "cars":
        draw.rounded_rectangle([cx - s * 1.3, cy + s * 0.1, cx + s * 1.3, cy + s * 0.62], radius=s * 0.22, outline=white, width=line)
        draw.polygon(
            [
                (cx - s * 0.72, cy + s * 0.1),
                (cx - s * 0.38, cy - s * 0.42),
                (cx + s * 0.42, cy - s * 0.42),
                (cx + s * 0.78, cy + s * 0.1),
            ],
            outline=white,
            width=line,
        )
        for dx in (-s * 0.72, s * 0.72):
            draw.ellipse([cx + dx - s * 0.26, cy + s * 0.48, cx + dx + s * 0.26, cy + s * 1.0], outline=white, width=line)
    elif category == "music":
        draw.ellipse([cx - s * 0.95, cy + s * 0.25, cx - s * 0.25, cy + s * 0.85], outline=white, width=line)
        draw.line([(cx - s * 0.25, cy + s * 0.55), (cx - s * 0.25, cy - s * 1.25)], fill=white, width=line)
        draw.line([(cx - s * 0.25, cy - s * 1.25), (cx + s * 0.85, cy - s * 0.9)], fill=white, width=line)
        draw.line([(cx + s * 0.85, cy - s * 0.9), (cx + s * 0.85, cy - s * 0.2)], fill=white, width=line)
        draw.ellipse([cx + s * 0.15, cy - s * 0.05, cx + s * 0.85, cy + s * 0.55], outline=white, width=line)
    elif category == "culture":
        draw.polygon([(cx, cy - s * 1.2), (cx + s * 1.1, cy), (cx, cy + s * 1.2), (cx - s * 1.1, cy)], outline=white, width=line)
        draw.rectangle([cx - s * 0.55, cy - s * 0.55, cx + s * 0.55, cy + s * 0.55], outline=soft, width=line)
        for dx, dy in ((0, -1.45), (1.45, 0), (0, 1.45), (-1.45, 0)):
            draw.ellipse(
                [cx + dx * s - s * 0.12, cy + dy * s - s * 0.12, cx + dx * s + s * 0.12, cy + dy * s + s * 0.12],
                fill=soft,
            )
    elif category == "sports":
        draw.ellipse([cx - s * 1.15, cy - s * 1.15, cx + s * 1.15, cy + s * 1.15], outline=white, width=line)
        draw.regular_polygon((cx, cy, s * 0.52), n_sides=5, rotation=math.pi / 2, outline=white, width=line)
        for angle in (0.3, 1.55, 2.8, 4.05, 5.3):
            draw.line(
                [
                    (cx + math.cos(angle) * s * 0.55, cy + math.sin(angle) * s * 0.55),
                    (cx + math.cos(angle) * s * 1.15, cy + math.sin(angle) * s * 1.15),
                ],
                fill=soft,
                width=line,
            )
    elif category == "health":
        draw.rectangle([cx - s * 0.36, cy - s * 1.1, cx + s * 0.36, cy + s * 1.1], outline=white, width=line)
        draw.rectangle([cx - s * 1.1, cy - s * 0.36, cx + s * 1.1, cy + s * 0.36], outline=white, width=line)
        draw.line(
            [
                (cx - s * 1.35, cy + s * 1.45),
                (cx - s * 0.7, cy + s * 1.45),
                (cx - s * 0.4, cy + s * 1.1),
                (cx - s * 0.1, cy + s * 1.45),
                (cx + s * 0.5, cy + s * 1.45),
            ],
            fill=soft,
            width=line,
        )
    elif category == "tech":
        draw.rounded_rectangle([cx - s * 0.9, cy - s * 0.9, cx + s * 0.9, cy + s * 0.9], radius=s * 0.16, outline=white, width=line)
        draw.rounded_rectangle([cx - s * 0.42, cy - s * 0.42, cx + s * 0.42, cy + s * 0.42], radius=s * 0.08, outline=soft, width=line)
        for i in range(4):
            off = -s * 0.6 + i * s * 0.4
            draw.line([(cx - s * 1.35, cy + off), (cx - s * 0.9, cy + off)], fill=white, width=line)
            draw.line([(cx + s * 0.9, cy + off), (cx + s * 1.35, cy + off)], fill=white, width=line)
            draw.line([(cx + off, cy - s * 1.35), (cx + off, cy - s * 0.9)], fill=white, width=line)
            draw.line([(cx + off, cy + s * 0.9), (cx + off, cy + s * 1.35)], fill=white, width=line)
    elif category == "education":
        draw.line([(cx, cy - s * 0.55), (cx, cy + s * 1.0)], fill=white, width=line)
        for side in (-1, 1):
            draw.polygon(
                [
                    (cx, cy - s * 0.55),
                    (cx + side * s * 1.35, cy - s * 0.95),
                    (cx + side * s * 1.35, cy + s * 0.55),
                    (cx, cy + s * 1.0),
                ],
                outline=white,
                width=line,
            )
            for i in range(3):
                y = cy - s * 0.4 + i * s * 0.33
                draw.line([(cx + side * s * 0.35, y), (cx + side * s * 1.0, y - s * 0.12)], fill=soft, width=line)
    elif category == "world":
        draw.ellipse([cx - s * 1.15, cy - s * 1.15, cx + s * 1.15, cy + s * 1.15], outline=white, width=line)
        for k in (0.35, 0.7, 1.0):
            draw.ellipse([cx - s * 1.15 * k, cy - s * 1.15, cx + s * 1.15 * k, cy + s * 1.15], outline=soft, width=line)
        draw.line([(cx - s * 1.15, cy), (cx + s * 1.15, cy)], fill=white, width=line)
        draw.arc([cx - s * 1.15, cy - s * 1.15, cx + s * 1.15, cy + s * 1.15], start=-60, end=60, fill=white, width=line)
    return img


def build(category: str, accent: str) -> Image.Image:
    acc = hex_rgb(accent)
    img = gradient(acc)
    img = band(img, acc)
    img = rings(img, acc)
    img = Image.alpha_composite(img, motif(category))
    return img.convert("RGB").resize((SIZE, SIZE), Image.LANCZOS)


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for category, (accent, _) in CATEGORIES.items():
        image = build(category, accent)
        path = OUT / f"{category}.png"
        image.save(path, "PNG", optimize=True)
        print(f"wrote {path} ({path.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
