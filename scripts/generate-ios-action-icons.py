#!/usr/bin/env python3
"""Export iOS Action icons from the exact Control Center symbol outlines.

Requires Pillow. Run after editing NarrasonControlAssets.xcassets.
"""
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parents[1]


def export(symbol: str, catalog: str) -> None:
    source = ROOT / "clients/apple/NarrasonControlAssets.xcassets" / f"{symbol}.symbolset/{symbol}.svg"
    group = next(e for e in ET.parse(source).iter() if e.get("id") == "Regular-M")
    polygons = []
    for path in group:
        outline = path.attrib["d"]
        # These brand silhouettes are compound polygon paths, including holes.
        if set(re.findall(r"[A-Za-z]", outline)) - {"M", "L", "Z"}:
            raise ValueError(f"Unsupported SVG path command in {source}")
        for subpath in re.findall(r"M([^M]+)", outline):
            coordinates = [float(v) for v in re.findall(r"-?\d+(?:\.\d+)?", subpath)]
            polygons.append(list(zip(coordinates[::2], coordinates[1::2])))
    xs = [x for p in polygons for x, y in p]
    ys = [y for p in polygons for x, y in p]
    size, margin = 2048, 160
    scale = (size - margin * 2) / max(max(xs) - min(xs), max(ys) - min(ys))
    ox = (size - (max(xs) - min(xs)) * scale) / 2 - min(xs) * scale
    oy = (size - (max(ys) - min(ys)) * scale) / 2 - min(ys) * scale
    mask = Image.new("1", (size, size))
    for polygon in polygons:
        layer = Image.new("1", (size, size))
        ImageDraw.Draw(layer).polygon([(ox + x * scale, oy + y * scale) for x, y in polygon], fill=1)
        mask = ImageChops.logical_xor(mask, layer)
    image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    image.putalpha(mask.convert("L"))
    folder = ROOT / "clients/ios/NarrasonLocal/Actions" / f"{catalog}.xcassets"
    icons = folder / "AppIcon.appiconset"
    icons.mkdir(parents=True, exist_ok=True)
    info = {"author": "xcode", "version": 1}
    (folder / "Contents.json").write_text(json.dumps({"info": info}, indent=2) + "\n")
    (icons / "Contents.json").write_text(json.dumps({
        "images": [{"filename": "ActionIcon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
        "info": info,
    }, indent=2) + "\n")
    image.resize((1024, 1024), Image.Resampling.LANCZOS).save(icons / "ActionIcon.png")


if __name__ == "__main__":
    export("NarrasonNarrate", "NarrateAssets")
    export("NarrasonListenLater", "ListenLaterAssets")
