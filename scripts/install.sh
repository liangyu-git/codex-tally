#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SKIP_DMG=1 bash scripts/build-app.sh
destination="${TALLY_INSTALL_DIR:-$HOME/Applications}"
mkdir -p "$destination"
staging="$(mktemp -d "$destination/.codex-tally.XXXXXX")"
cleanup() {
    if [[ ! -d "$destination/Codex Tally.app" && -d "$staging/previous.app" ]]; then mv "$staging/previous.app" "$destination/Codex Tally.app"; fi
    rm -rf "$staging"
}
trap cleanup EXIT
ditto "dist/Codex Tally.app" "$staging/Codex Tally.app"
if [[ -d "$destination/Codex Tally.app" ]]; then mv "$destination/Codex Tally.app" "$staging/previous.app"; fi
mv "$staging/Codex Tally.app" "$destination/Codex Tally.app"
echo "Installed: $destination/Codex Tally.app"
if [[ "${1:-}" != "--no-open" ]]; then open "$destination/Codex Tally.app"; fi
