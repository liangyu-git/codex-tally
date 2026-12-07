#!/usr/bin/env python3
"""Create an HD product demo from the app's native synthetic-data renders."""
from pathlib import Path
import json
import math
import shutil
import subprocess
from functools import lru_cache
from PIL import Image, ImageDraw, ImageFilter, ImageFont

root = Path(__file__).resolve().parents[1]
previews = root / ".oil-ui/menu-bar-v2/previews"
frames = root / ".oil-ui/menu-bar-v2/demo-frames"
output = root / "docs/assets"
frames.mkdir(parents=True, exist_ok=True)
output.mkdir(parents=True, exist_ok=True)
manifest = json.loads((previews / "manifest.json").read_text())
width, height, fps = 1280, 1040, 20

@lru_cache(maxsize=16)
def font(size, mono=False, weight="Regular"):
    path = "/System/Library/Fonts/SFNSMono.ttf" if mono else "/System/Library/Fonts/SFNS.ttf"
    result = ImageFont.truetype(path, size)
    result.set_variation_by_name(weight)
    return result

base = Image.new("RGB", (width, height))
draw = ImageDraw.Draw(base)
for y in range(height):
    t = y / height
    draw.line((0, y, width, y), fill=(int(11 + t * 5), int(27 + t * 9), int(32 + t * 11)))
glow = Image.new("RGBA", base.size)
ImageDraw.Draw(glow).ellipse((500, 100, 1330, 1050), fill=(22, 111, 119, 65))
base = Image.alpha_composite(base.convert("RGBA"), glow.filter(ImageFilter.GaussianBlur(100)))
draw = ImageDraw.Draw(base)
bar = Image.new("RGBA", base.size)
ImageDraw.Draw(bar).rounded_rectangle((24, 20, 1256, 77), radius=16, fill=(255, 255, 255, 17), outline=(255, 255, 255, 22))
base = Image.alpha_composite(base, bar)
draw = ImageDraw.Draw(base)
draw.text((48, 37), "CODEX TALLY  /  MENU BAR", font=font(17, True), fill="#AEC3C5")
icon = Image.open(root / "Sources/CodexTally/Resources/Brand/AppIcon.png").convert("RGBA")
icon.thumbnail((88, 88), Image.Resampling.LANCZOS)
base.alpha_composite(icon, (56, 152))
draw = ImageDraw.Draw(base)
draw.text((157, 173), "Codex Tally", font=font(32, weight="Semibold"), fill="#F0F7F7")
draw.text((62, 292), "Your Codex usage.", font=font(48, weight="Semibold"), fill="#F3F8F7")
draw.text((62, 354), "A glance away.", font=font(48, weight="Semibold"), fill="#83CED0")
draw.text((64, 456), "Native to your Mac.\nPrivate by design.", font=font(25), spacing=12, fill="#B4C8CA")
draw.text((64, 940), "NO SIGN-IN. NO TELEMETRY.", font=font(16, True), fill="#91AAAD")
draw.text((64, 972), "Local logs. Clearly labeled API estimates.", font=font(17), fill="#91AAAD")
draw.text((1010, 1010), "UI demo · synthetic data", font=font(14), fill="#8AA5A8")

panel_size = (560, 896)
panel_at = (680, 98)
images = {}
for name in ["daily-dark", "weekly-dark", "monthly-dark", "status-default", "status-combined"]:
    image = Image.open(previews / (name + ".png")).convert("RGBA")
    if name.startswith("status-"):
        image = image.resize((560, 463), Image.Resampling.LANCZOS)
    else:
        image = image.resize(panel_size, Image.Resampling.LANCZOS)
    mask = Image.new("L", image.size)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, image.width - 1, image.height - 1), radius=25, fill=255)
    image.putalpha(mask)
    images[name] = image

steps = [
    (0, "daily-dark", "01 / DAILY", "See today at a glance.", "Input, cache, and output.\nOne total that adds up."),
    (2.5, "weekly-dark", "02 / WEEKLY", "Find your weekly rhythm.", "Switch the view.\nKeep the context."),
    (5, "monthly-dark", "03 / MONTHLY", "Zoom out to the month.", "A longer view,\nwithout another dashboard."),
    (7.5, "status-default", "04 / MAKE IT YOURS", "Choose what stays visible.", "Today's tokens by default.\nYour choice after that."),
    (8.8, "status-combined", "04 / MAKE IT YOURS", "Tokens. Cost. Your call.", "Pick up to three metrics.\nThe menu bar updates with you."),
    (11, "daily-dark", "01 / DAILY", "Back to your flow.", "Quiet when idle.\nFresh when your logs change."),
]
status_glyph = Image.open(root / "Sources/CodexTally/Resources/Icons/status.png").convert("RGBA").resize((25, 25), Image.Resampling.LANCZOS)

def panel_layer(name):
    layer = Image.new("RGBA", base.size)
    image = images[name]
    x, y = panel_at
    if name.startswith("status-"):
        y += 140
    shadow = Image.new("RGBA", base.size)
    ImageDraw.Draw(shadow).rounded_rectangle((x, y + 12, x + image.width, y + image.height + 12), radius=28, fill=(0, 0, 0, 125))
    layer = Image.alpha_composite(layer, shadow.filter(ImageFilter.GaussianBlur(18)))
    layer.alpha_composite(image, (x, y))
    return layer

layers = {step[1]: panel_layer(step[1]) for step in steps}
for index in range(12 * fps):
    t = index / fps
    current = max(i for i, step in enumerate(steps) if step[0] <= t)
    start, name, section, title, description = steps[current]
    frame = base.copy()
    layer = layers[name]
    if current and t - start < 0.22:
        amount = (t - start) / 0.22
        amount = amount * amount * (3 - 2 * amount)
        layer = Image.blend(layers[steps[current - 1][1]], layer, amount)
    if t < 0.35:
        layer = layer.copy()
        layer.putalpha(layer.getchannel("A").point(lambda value: int(value * min(1, t / 0.35))))
    frame = Image.alpha_composite(frame, layer)
    d = ImageDraw.Draw(frame)
    d.text((64, 664), section, font=font(17, True), fill="#73C4C8")
    d.text((64, 708), title, font=font(29), fill="#EDF5F5")
    d.text((64, 763), description, font=font(21), spacing=12, fill="#AEC3C5")
    value = manifest["daily"]["tokensAndCost" if t >= 8.8 else "tokens"]
    value_font = font(20, True)
    value_width = d.textbbox((0, 0), value, font=value_font)[2]
    x = 1215 - value_width
    frame.alpha_composite(status_glyph, (x - 36, 36))
    d = ImageDraw.Draw(frame)
    d.text((x, 37), value, font=value_font, fill="#ECF8F8")
    frame.convert("RGB").save(frames / f"frame-{index:04d}.png")

ffmpeg = shutil.which("ffmpeg")
if ffmpeg is None:
    raise SystemExit("ffmpeg is required to encode GIF and MP4 files.")
subprocess.run([ffmpeg, "-y", "-hide_banner", "-loglevel", "error", "-framerate", str(fps), "-i", str(frames / "frame-%04d.png"),
    "-c:v", "libx264", "-crf", "17", "-preset", "slow", "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(output / "demo.mp4")], check=True)
subprocess.run([ffmpeg, "-y", "-hide_banner", "-loglevel", "error", "-framerate", str(fps), "-i", str(frames / "frame-%04d.png"),
    "-filter_complex", "split[a][b];[a]palettegen=max_colors=256:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle",
    "-loop", "0", str(output / "demo.gif")], check=True)
Image.open(frames / "frame-0024.png").save(output / "poster.png", optimize=True)
print("Created 1280×1040, 20 fps GIF/MP4 from native synthetic-data views.")
