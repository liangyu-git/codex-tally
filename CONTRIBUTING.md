# Contributing

Codex Tally is a native macOS app built with Swift 6, SwiftUI, AppKit and Swift Charts. No external packages or Node runtime are required.

1. Install Xcode 16 or later and select its command-line tools.
2. Run `swift test` to check parsing, deduplication, pricing, calendar boundaries and incremental reads.
3. Run `bash scripts/build-app.sh`, then open `dist/Codex Tally.app`.
4. For a standalone dashboard during development, run `dist/Codex Tally.app/Contents/MacOS/CodexTally --show`.

`--render-preview /tmp/CodexTallyPreviews` renders all three periods in light/dark appearance using synthetic usage data. It does not read user logs or capture the desktop. This helps inspect layout; it does not replace real interaction testing.

Keep usage parsing, projections, configuration models and geometry in `Sources/UsageCore`; UI and native monitoring live in `Sources/CodexTally`. UI copy supports Traditional Chinese and English. Preserve keyboard access, VoiceOver descriptions, reduced motion, and light/dark appearances.

Never commit real session logs, prompts, response IDs, local usage caches, credentials, or screenshots containing another person's data. Parser regressions should use small synthetic fixtures in tests. Changes to cost calculations should include a test with explicit expected monetary values.

Bundled rates are reviewed snapshots. To refresh them deliberately, run `python3 scripts/update-pricing.py` and review the diff. There is no runtime pricing download.

Run `bash scripts/verify.sh` before submitting a change. It checks architecture rules, optimized assets and possible credential leaks, runs the tests, creates signed local packages, and exercises the native file-event pipeline. `--benchmark` provides a real-index sample; document the machine, interval and workload when sharing results.

Use Conventional Commits (`feat: …`, `fix: …`, `docs: …`) for commit messages. See [Releasing](docs/RELEASING.md) for versioned packages and the Homebrew tap.

To reproduce the README media, install `ffmpeg`, render `--render-preview .oil-ui/menu-bar-v2/previews --english`, then run `uv run --no-project --with pillow python scripts/make-demo.py`. The renderer uses hidden native windows at 2× scale; the GIF presents those view states with synthetic records. It is not a desktop recording or a frame-rate measurement.

Generated artwork is committed under `Sources/CodexTally/Resources/`; prompts live in `assets/prompts/`. Builds must work without image API access or credentials. New raw generations can be normalized with `uv run --no-project --with pillow python scripts/process-assets.py`. The key used to create artwork must stay outside the repository and app bundle.
