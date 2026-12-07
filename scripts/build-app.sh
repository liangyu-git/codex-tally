#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

signing_identity="${SIGNING_IDENTITY:--}"
notary_profile="${NOTARY_PROFILE:-}"
if [[ -n "$notary_profile" && "$signing_identity" == "-" ]]; then
    echo "NOTARY_PROFILE requires a Developer ID Application SIGNING_IDENTITY." >&2
    exit 1
fi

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
notarize_archive() {
    xcrun notarytool submit "$1" --keychain-profile "$notary_profile" \
        --wait --timeout 20m --output-format json > "$staging/notary-result.json"
    python3 - "$staging/notary-result.json" <<'PY'
import json
import sys
with open(sys.argv[1]) as file:
    result = json.load(file)
if result.get("status") != "Accepted":
    raise SystemExit(f"Apple notarization was not accepted: {result.get('id')} ({result.get('status')})")
PY
}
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
signing_options=(--force --sign "$signing_identity")
if [[ "$signing_identity" != "-" ]]; then signing_options+=(--options runtime --timestamp); fi
codesign "${signing_options[@]}" "$app"
codesign --verify --deep --strict "$app"
if [[ -n "$notary_profile" ]]; then
    signature_details="$(codesign --display --verbose=4 "$app" 2>&1)"
    if [[ "$signature_details" != *"Authority=Developer ID Application:"* ]]; then
        echo "Apple notarization requires a Developer ID Application certificate, not Apple Development." >&2
        exit 1
    fi
    ditto -c -k --sequesterRsrc --keepParent "$app" "$staging/notary-submission.zip"
    notarize_archive "$staging/notary-submission.zip"
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose "$app"
fi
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
    if [[ -n "$notary_profile" ]]; then
        disk_image="dist/Codex-Tally-macOS-${TALLY_ARCH:-$(uname -m)}.dmg"
        codesign --force --timestamp --sign "$signing_identity" "$disk_image"
        notarize_archive "$disk_image"
        xcrun stapler staple "$disk_image"
        xcrun stapler validate "$disk_image"
        spctl --assess --type open --context context:primary-signature --verbose "$disk_image"
    fi
fi
echo "Built: $PWD/$app"
echo "Archive: $PWD/$archive"
