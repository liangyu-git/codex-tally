#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 scripts/check.py
swift test
bash scripts/build-app.sh
"dist/Codex Tally.app/Contents/MacOS/CodexTally" --verify-runtime
