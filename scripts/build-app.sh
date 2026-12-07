#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

configuration="${CONFIGURATION:-release}"
build_options=(-c "$configuration")
if [[ -n "${TALLY_ARCH:-}" ]]; then build_options+=(--arch "$TALLY_ARCH"); fi
swift build "${build_options[@]}"
binary_directory="$(swift build "${build_options[@]}" --show-bin-path)"
mkdir -p dist
staging="$(mktemp -d dist/.package.XXXXXX)"
cleanup() {
    if [[ ! -d "dist/Codex Tally.app" && -d "$staging/previous.app" ]]; then mv "$staging/previous.app" "dist/Codex Tally.app"; fi
    rm -rf "$staging"
}
trap cleanup EXIT
app="$staging/Codex Tally.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary_directory/CodexTally" "$app/Contents/MacOS/CodexTally"
ditto "$binary_directory/CodexTally_UsageCore.bundle" "$app/Contents/Resources/CodexTally_UsageCore.bundle"
ditto "$binary_directory/CodexTally_CodexTally.bundle" "$app/Contents/Resources/CodexTally_CodexTally.bundle"
cp packaging/Info.plist "$app/Contents/Info.plist"
mkdir -p "$app/Contents/Resources/Licenses"
cp LICENSE "$app/Contents/Resources/Licenses/CodexTally-MIT.txt"
cp LICENSES/LiteLLM-MIT.txt "$app/Contents/Resources/Licenses/LiteLLM-MIT.txt"
cp THIRD_PARTY_NOTICES.md "$app/Contents/Resources/Licenses/THIRD_PARTY_NOTICES.md"
swift scripts/make-icon.swift Sources/CodexTally/Resources/Brand/AppIcon.png "$app/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign "${SIGNING_IDENTITY:--}" "$app"
codesign --verify --deep --strict "$app"
if [[ -d "dist/Codex Tally.app" ]]; then mv "dist/Codex Tally.app" "$staging/previous.app"; fi
mv "$app" "dist/Codex Tally.app"
app="dist/Codex Tally.app"
archive="dist/Codex-Tally-macOS-${TALLY_ARCH:-$(uname -m)}.zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"
if [[ "${SKIP_DMG:-0}" != "1" ]]; then
    mkdir -p "$staging/dmg"
    ditto "$app" "$staging/dmg/Codex Tally.app"
    ln -s /Applications "$staging/dmg/Applications"
    hdiutil create -quiet -ov -format UDZO -volname "Codex Tally" -srcfolder "$staging/dmg" "dist/Codex-Tally-macOS-${TALLY_ARCH:-$(uname -m)}.dmg"
fi
echo "Built: $PWD/$app"
echo "Archive: $PWD/$archive"
