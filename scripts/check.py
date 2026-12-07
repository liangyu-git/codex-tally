#!/usr/bin/env python3
"""Small deterministic architecture and release-asset checks; no external packages."""
from pathlib import Path
import re
import struct
import sys

root = Path(__file__).resolve().parents[1]
errors = []
for path in (root / "Sources").rglob("*.swift"):
    text = path.read_text()
    relative = path.relative_to(root)
    if "UsageCore" in path.parts and re.search(r"^import (AppKit|SwiftUI|Charts|ServiceManagement)\b", text, re.M):
        errors.append(f"{relative}: keep platform UI out of UsageCore; use a Sendable snapshot from UsageEngine.")
    if re.search(r"\bTimer\.(scheduledTimer|init)\b", text) and path.name != "UsageMonitor.swift":
        errors.append(f"{relative}: centralize refresh scheduling in UsageMonitor; do not add per-view timers.")
    if re.search(r"\bURLSession\b|^import (Network|FoundationNetworking)\b|OPENAI_API_KEY", text, re.M):
        errors.append(f"{relative}: runtime source must remain local; image generation belongs in maintenance tools.")
    if "NSPopover" in text:
        errors.append(f"{relative}: use StatusPanelController and tested PanelGeometry for screen-safe placement.")
store = (root / "Sources/CodexTally/UsageStore.swift").read_text()
if re.search(r"FileHandle|Data\(contentsOf:|\bLogIndex\(", store):
    errors.append("UsageStore: move file I/O to UsageEngine/LogIndex; keep the main actor responsive.")

for name in ["status", "refresh", "settings", "more", "previous", "next", "privacy", "folder", "power", "warning", "check", "calendar"]:
    path = root / f"Sources/CodexTally/Resources/Icons/{name}.png"
    if not path.is_file() or path.read_bytes()[:8] != b"\x89PNG\r\n\x1a\n":
        errors.append(f"Missing generated template asset: {path.relative_to(root)}")
    elif struct.unpack(">II", path.read_bytes()[16:24]) != (64, 64) or path.stat().st_size > 24_000:
        errors.append(f"{path.relative_to(root)}: glyphs must be optimized 64×64 PNGs under 24 KB.")

for path in root.rglob("*"):
    if any(part in {".git", ".build", ".oil-ui", "dist", "output", "__pycache__"} for part in path.relative_to(root).parts) or not path.is_file():
        continue
    if path.name.startswith(".env") or path.suffix == ".key":
        errors.append(f"{path.relative_to(root)}: private credentials must live outside the project.")
    if path.suffix in {".swift", ".py", ".sh", ".md", ".json", ".yml", ".txt"}:
        if re.search(r"sk-(?:proj-)?[A-Za-z0-9_-]{32,}", path.read_text(errors="replace")):
            errors.append(f"{path.relative_to(root)}: possible private key; remove it before packaging.")

for document in [root / "README.md", root / "README.zh-TW.md"]:
    if not document.exists():
        continue
    for target in re.findall(r"!\[[^\]]*\]\(([^)]+)\)", document.read_text()):
        if not target.startswith("https://") and not (document.parent / target).is_file():
            errors.append(f"{document.name}: missing image {target}")

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("Architecture, scheduler ownership, local-only runtime, optimized icons, documentation assets, and credential checks passed.")
