#!/usr/bin/env python3
"""Validate the release identity and generate checksums plus the Homebrew cask."""
import argparse
import hashlib
from pathlib import Path
import plistlib
import re
import subprocess

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--tag", help="Require this tag to match the packaged app version")
args = parser.parse_args()

with (root / "packaging/Info.plist").open("rb") as file:
    expected = plistlib.load(file)
version = expected["CFBundleShortVersionString"]
if not re.fullmatch(r"\d+\.\d+\.\d+", version):
    parser.error("CFBundleShortVersionString must use major.minor.patch")
if args.tag and args.tag != f"v{version}":
    parser.error(f"Tag {args.tag} does not match app version {version}")

app = root / "dist/Codex Tally.app"
with (app / "Contents/Info.plist").open("rb") as file:
    packaged = plistlib.load(file)
for key in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion"):
    if packaged.get(key) != expected[key]:
        parser.error(f"Packaged app has a different {key}; rebuild before releasing")
architectures = subprocess.check_output(
    ["lipo", "-archs", str(app / "Contents/MacOS/CodexTally")], text=True
).split()
if architectures != ["arm64"]:
    parser.error("This release cask requires a verified arm64 app")
subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)

artifacts = [root / "dist" / f"Codex-Tally-macOS-arm64.{extension}" for extension in ("dmg", "zip")]
checksums = {}
for artifact in artifacts:
    digest = hashlib.sha256()
    with artifact.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(chunk)
    checksums[artifact.name] = digest.hexdigest()
(root / "dist/SHA256SUMS.txt").write_text(
    "".join(f"{digest}  {name}\n" for name, digest in checksums.items())
)
template = (root / "packaging/homebrew/codex-tally.rb.template").read_text()
cask = template.replace("@VERSION@", version).replace("@SHA256@", checksums[artifacts[0].name])
destination = root / "dist/homebrew/codex-tally.rb"
destination.parent.mkdir(parents=True, exist_ok=True)
destination.write_text(cask)
print(f"Prepared v{version}: two SHA-256 checksums and {destination.relative_to(root)}")
