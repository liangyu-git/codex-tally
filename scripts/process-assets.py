#!/usr/bin/env python3
"""Normalize generated artwork into small, cached native image assets."""
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

root = Path(__file__).resolve().parents[1]
resources = root / "Sources/CodexTally/Resources"
(resources / "Brand").mkdir(parents=True, exist_ok=True)
(resources / "Icons").mkdir(parents=True, exist_ok=True)

source = root / "output/imagegen/app-icon-v2.png"
if source.exists():
    icon = Image.open(source).convert("RGB")
    channels = icon.split()
    minimum = ImageChops.darker(ImageChops.darker(channels[0], channels[1]), channels[2])
    mask = minimum.point(lambda value: 255 if value > 228 else 0)
    ImageDraw.floodfill(mask, (0, 0), 128)
    alpha = mask.point(lambda value: 0 if value == 128 else 255).filter(ImageFilter.GaussianBlur(0.45))
    icon.putalpha(alpha)
    icon.save(resources / "Brand/AppIcon.png", optimize=True)

previews = []
for source in sorted((root / "output/imagegen/glyphs").glob("*.png")):
    mask = ImageOps.autocontrast(Image.open(source).convert("L"), cutoff=0.5)
    mask = mask.point(lambda value: 0 if value < 45 else value)
    bounds = mask.point(lambda value: 255 if value > 110 else 0).getbbox()
    if bounds is None:
        raise ValueError(f"Empty generated glyph: {source.name}")
    mask = mask.crop(bounds)
    mask.thumbnail((52, 52), Image.Resampling.LANCZOS)
    alpha = Image.new("L", (64, 64), 0)
    alpha.paste(mask, ((64 - mask.width) // 2, (64 - mask.height) // 2))
    if source.stem in {"folder", "calendar", "privacy", "settings", "status", "more"}:
        alpha = alpha.filter(ImageFilter.MaxFilter(3))
    if source.stem == "more":
        holes = alpha.point(lambda value: 255 if value < 80 else 0)
        ImageDraw.floodfill(holes, (0, 0), 128)
        alpha = ImageChops.lighter(alpha, holes.point(lambda value: 255 if value == 255 else 0))
    glyph = Image.new("RGBA", (64, 64), "white")
    glyph.putalpha(alpha)
    glyph.save(resources / "Icons" / source.name, optimize=True)
    previews.append((source.stem, glyph))

previous = resources / "Icons/previous.png"
if previous.exists():
    ImageOps.mirror(Image.open(previous)).save(resources / "Icons/next.png", optimize=True)

sheet = Image.new("RGB", (600, 150 * ((len(previews) + 3) // 4)), "#182529")
draw = ImageDraw.Draw(sheet)
for index, (name, glyph) in enumerate(previews):
    x, y = (index % 4) * 150, (index // 4) * 150
    sheet.paste(glyph, (x + 43, y + 20), glyph)
    draw.text((x + 25, y + 102), name, fill="white")
if previews:
    sheet.save(root / ".oil-ui/menu-bar-v2/generated-glyphs.png")
print(f"Prepared app artwork and {len(previews)} template glyphs.")
