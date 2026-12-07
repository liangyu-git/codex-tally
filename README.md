# Codex Tally

**Your Codex usage. A glance away.**

A native macOS menu bar app for tokens, cache efficiency, and clearly labeled API cost estimates. Open it when you need the detail. Let it stay quiet while you work.

[繁體中文](README.zh-TW.md) · [Verification](docs/VERIFICATION.md) · [Contributing](CONTRIBUTING.md) · [MIT license](LICENSE)

![Codex Tally: daily, weekly, monthly, and a customizable menu bar](docs/assets/demo.gif)

**macOS 14+** · **SwiftUI + Swift Charts** · **Local data** · **No API key required**

The 1280 × 1040 demo uses native app views and synthetic usage data. [Watch the sharper MP4](docs/assets/demo.mp4) or [open the still image](docs/assets/poster.png).

## Made for a quick glance

| In the menu bar | In the panel |
| --- | --- |
| Today's total tokens by default | Daily, weekly, and monthly charts |
| Choose up to three metrics | Uncached input, cached input, and output |
| Today, this week, or this month | Per-model usage and API-equivalent estimates |
| Icon on/off and compact/full numbers | Historical navigation and hover breakdowns |
| Updates while the panel stays closed | Light/dark appearance and reduced motion |

Customize tokens, estimated cost, all input, cached input, output, request count, or cache hit rate. Your menu bar period is independent of the chart you are browsing. Hover over the menu bar readout for exact values, its period, and the last check time. Compact numbers are rounded; turn them off when every digit matters. A `*` beside an estimate means unpriced models are excluded.

## Install

### With Homebrew

On Homebrew 7 or newer, first add the tap and trust this cask:

```sh
brew tap liangyu-git/tap
brew trust --cask liangyu-git/tap/codex-tally
brew install --cask liangyu-git/tap/codex-tally
```

On older Homebrew versions, omit the `brew trust` line. The project's [Homebrew tap](https://github.com/liangyu-git/homebrew-tap) installs the packaged app. **Apple Silicon, macOS 14+**; no Xcode or API key needed. Launch **Codex Tally** from Applications; it appears in the menu bar.

The current preview uses ad hoc signing and is not notarized by Apple. If macOS says “Apple could not verify Codex Tally”:

1. Click **Done** in the warning.
2. Open **System Settings → Privacy & Security**, then scroll to **Security**.
3. Find Codex Tally and click **Open Anyway**, then confirm.

New preview versions may need approval again. This is a per-app approval; the tap does not disable Gatekeeper or remove quarantine. A paid Apple developer account is not required to use or build the app.

```sh
brew upgrade --cask liangyu-git/tap/codex-tally
brew uninstall --cask codex-tally
```

Standard uninstall preserves preferences and the local usage index.

### With a packaged app

1. Download the Apple Silicon DMG from [Releases](https://github.com/liangyu-git/codex-tally/releases). Intel Macs can build from source below.
2. Drag **Codex Tally** into **Applications**, then launch it.
3. Click the chart icon in the menu bar. The app has no Dock icon.

Use the gear button to customize the readout, choose a source folder, switch language, or enable launch at login.

The current build is a preview with ad hoc signing. Developer ID signing and Apple notarization are not configured yet. A packaged app needs no Xcode or command-line runtime.

### From source

Requires **Xcode 16+ / Swift 6**. From a downloaded or cloned source folder:

```sh
bash scripts/install.sh
```

This builds and installs the app in `~/Applications`, then opens it. It does not need administrator access. For a different destination, set `TALLY_INSTALL_DIR`; use `--no-open` to install without launching.

To create an app, ZIP, and drag-to-install DMG without installing:

```sh
bash scripts/build-app.sh
```

Outputs are written to `dist/`. Set `TALLY_ARCH=arm64` or `TALLY_ARCH=x86_64` to select an architecture. No third-party Swift packages are required.

## Quiet by design

Codex Tally combines **FSEvents** discovery with direct filesystem notifications for up to 32 recently modified logs. This catches ongoing writes even while Codex keeps a rollout open. Bursts are coalesced for 150 ms, and known changes read only appended content from affected logs. One relaxed 60-second recovery check covers missed events and older files outside the direct watch set.

Parsing and aggregation run in background actors. Reports are cached by data revision and period, so unchanged data does not rebuild charts or totals. Ordinary chronological appends avoid sorting the complete retained history. The panel's native view tree is created on open and released on close.

In one quiet **12.5-second** sample on an **Apple M2** with **172 local log files**, the native offscreen UI and real index used about **0.006% of one CPU core**, with zero report rebuilds and zero file-event batches. Initial indexing and active updates do more work. This is a local observation, not a performance guarantee; [methods and limits are documented](docs/VERIFICATION.md).

## Your data stays here

- Reads `~/.codex/sessions/` and `~/.codex/archived_sessions/`, or folders you choose.
- Supports `CODEX_HOME`, including comma-separated homes when present at launch.
- No account sign-in, API key, telemetry, or background network calls.
- Does not open authentication files or modify Codex logs.
- Stores a user-only usage index in `~/Library/Application Support/CodexTally/`.

The artwork is already bundled. You do not need an image-generation account or key to use or build the app.

## What the numbers mean

**Total tokens = input + output.** Cached input is included in input. Reasoning is included in output. The chart splits the total into `input − cached`, `cached`, and `output`; cache hit rate is `cached / input`.

**Costs are API-equivalent estimates, not ChatGPT invoices or remaining quota.** Public [LiteLLM rates](https://github.com/BerriAI/litellm/blob/main/model_prices_and_context_window.json) are bundled with a snapshot date visible in Settings. Published cache-read, service-tier, and long-context rates are applied when available. Unknown models remain unpriced, and partial estimates are labeled.

The index supports both cumulative `token_count` and newer `token_usage_record` logs. It handles paired UI-event duplication, response-ID copies across homes, active/archive precedence, and identifiable copied parent usage.

Current boundaries:

- Reads plain `.jsonl`; compressed `.jsonl.zst` files are excluded with a notice.
- Reflects retained local logs after Codex writes them, usually at request completion. This is not token-by-token streaming or an account-wide quota monitor.
- Historical price changes, routing aliases, custom-provider rates, missing compaction usage, or legacy forks without reliable markers can differ from bills and ccusage.
- Index memory and storage grow with retained usage metadata. Initial scans are more expensive than steady-state updates.

## Built to be checked

```sh
bash scripts/verify.sh
```

One command checks architecture boundaries and assets, runs the Swift tests, packages the app, then verifies filesystem-driven updates and native resources in-process. [The feature map](docs/VERIFICATION.md) connects visible behavior to the checks that cover it.

Maintainers can follow the [release guide](docs/RELEASING.md) to create verified release assets and update the Homebrew cask.

The app icon and application glyphs were generated with `gpt-image-2` and optimized into local assets. [Prompts](assets/prompts/) and [third-party notices](THIRD_PARTY_NOTICES.md) are included. Media can be reproduced with `--render-preview` and `scripts/make-demo.py`; see [Contributing](CONTRIBUTING.md).

Codex Tally is an independent MIT-licensed project, unaffiliated with OpenAI, ccusage, or MacPaw.
