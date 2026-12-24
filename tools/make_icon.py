"""Draws the app icon layers and top shelf pictures into the asset catalogue."""
import json
import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).parent.parent / "App/Assets.xcassets"
BRAND = ROOT / "App Icon & Top Shelf Image.brandassets"
INFO = {"author": "xcode", "version": 1}
SAGE, SAND, TERRACOTTA = (158, 184, 143), (232, 214, 184), (212, 125, 92)


def write(folder, contents):
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "Contents.json").write_text(json.dumps({**contents, "info": INFO}, indent=2))


def backdrop(w, h):
    image = Image.new("RGB", (1, h))
    for y in range(h):
        f = y / h
        image.putpixel((0, y), tuple(round(a + (b - a) * f) for a, b in zip((74, 82, 64), (24, 23, 20))))
    return image.resize((w, h))


def emblem(w, h):
    """A listener's dome: arcs of sound with a dot overhead."""
    s = 4
    image = Image.new("RGBA", (w * s, h * s))
    draw = ImageDraw.Draw(image)
    cx, cy, unit = w * s / 2, h * s * 0.70, h * s
    for radius, color, width in ((0.50, SAGE, 0.035), (0.36, SAND, 0.035), (0.22, SAND, 0.035)):
        r = radius * unit
        draw.arc((cx - r, cy - r, cx + r, cy + r), 200, 340, fill=color, width=int(width * unit))
    r = 0.075 * unit
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=SAND)
    x, y = cx + 0.5 * unit * math.cos(math.radians(-55)), cy + 0.5 * unit * math.sin(math.radians(-55))
    draw.ellipse((x - r, y - r, x + r, y + r), fill=TERRACOTTA)
    return image.resize((w, h), Image.LANCZOS)


def imageset(folder, draw, w, h, scales):
    images = []
    for scale in scales:
        name = f"{scale}x.png"
        folder.mkdir(parents=True, exist_ok=True)
        draw(w * scale, h * scale).save(folder / name)
        images.append({"idiom": "tv", "filename": name, "scale": f"{scale}x"})
    write(folder, {"images": images})


def stack(name, w, h, scales):
    layers = {"Front": emblem, "Back": backdrop}
    for layer, draw in layers.items():
        write(BRAND / name / f"{layer}.imagestacklayer", {})
        imageset(BRAND / name / f"{layer}.imagestacklayer/Content.imageset", draw, w, h, scales)
    write(BRAND / name, {"layers": [{"filename": f"{layer}.imagestacklayer"} for layer in layers]})


def shelf(w, h):
    image = backdrop(w, h).convert("RGBA")
    image.alpha_composite(emblem(w, h))
    return image.convert("RGB")


write(ROOT, {})
stack("App Icon.imagestack", 400, 240, (1, 2))
stack("App Icon - App Store.imagestack", 1280, 768, (1,))
imageset(BRAND / "Top Shelf Image.imageset", shelf, 1920, 720, (1, 2))
imageset(BRAND / "Top Shelf Image Wide.imageset", shelf, 2320, 720, (1, 2))
write(BRAND, {"assets": [
    {"filename": "App Icon - App Store.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "1280x768"},
    {"filename": "App Icon.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "400x240"},
    {"filename": "Top Shelf Image Wide.imageset", "idiom": "tv", "role": "top-shelf-image-wide", "size": "2320x720"},
    {"filename": "Top Shelf Image.imageset", "idiom": "tv", "role": "top-shelf-image", "size": "1920x720"},
]})
