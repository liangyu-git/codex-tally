# Engineering review and feature map

This review applies the codebase → static checks → runtime evidence approach from Lauren Tan's [All Code Is Slop (Except Mine)](https://ai.engineer/talks/O_zcc6Xl12g-all-code-is-slop-except-mine). The supplied article and 431-entry transcript were reviewed. Swift equivalents here are actor boundaries, revision-based projections, deterministic geometry checks, and reusable native verification commands.

## Findings and implemented checks

| Finding in the initial version | Change | Repeatable evidence |
| --- | --- | --- |
| The popover capped height but did not guarantee a complete visible frame. A user observed content above the screen. | `StatusPanelController` positions a panel through `PanelGeometry`, using the status button's screen. | 189 positions across screen sizes, edges and negative monitor origins; the user confirmed the reopened panel is correctly positioned. |
| The menu bar stayed stale until the panel opened while Codex held a rollout open. | Bounded vnode notifications supplement FSEvents; a retained StatusItemPresenter subscribes without any mounted SwiftUI view. | The production UsageStore → monitor → scan → publisher → native button chain receives three held-open appends without a manual refresh. |
| Runtime verification used to refresh the engine manually after detecting an event. | Exercise the production store and presenter with private synthetic logs, preferences and clock. | Open-writer appends, new nested logs, restart, persisted settings, missing-source recovery and day rollover are checked. |
| Rapid navigation read the previous asynchronous report interval. | Navigation bounds use the selected date anchor immediately and reject future periods. | Consecutive back/forward/forward actions cannot enter the future; historical charts leave the status scope unchanged. |
| Data freshness and partial estimates were unclear in compact surfaces. | A labeled check time, checking feedback, exact menu bar tooltip, API-cost labels and marked partial amounts. | Native renders, configuration tests and production presenter checks. |
| Active appends sorted all retained requests repeatedly. | Unique chronological appends extend the ordered index; duplicates, corrections, source changes and late data keep the complete reconciliation path. | Incremental results are compared with a fresh index after appends, duplicates, late arrivals, corrections and deletion. |
| Every 2-second check rebuilt two reports on the main actor. | FSEvents, `UsageEngine`, data revisions and bounded report caching. | Tests assert idle and conversation-only writes do not rebuild reports. Static checks keep file I/O out of `UsageStore`. |
| A file event still rediscovered every log. | Known changed paths use a targeted scan. New directories/unknown paths and recovery checks rediscover sources. | Append/discover/delete tests check totals, file counts, and exact bytes read. |
| Foundation URL paths and FSEvents used different `/var` / `/private/var` representations. | A shared POSIX `SourcePath` canonicalizer normalizes source roots and changed paths. | Targeted tests assert one inspected file; native temporary-folder FSEvents verification exercises the alias. |
| A same-count file replacement could preserve removed usage. | Source membership compares keys, not just counts. | Replacement and targeted-deletion regression tests. |
| The native view tree was created while the panel was hidden. | Create content on open; release it on close. | `StatusPanelController` owns the view lifetime. |
| A development preview could receive a stale async projection. | Generation guards invalidate earlier work and reject production projections in preview stores. | Native renders use a consistent fixture clock and one manifest for panel/menu-bar values. |
| Installation needed manual build and launch steps; binary artifacts could lose permissions. | User-local installer, atomic app replacement, ZIP and DMG packaging. | Build signature verification, package checks, and CI artifacts. |
| Runtime behavior lacked a reusable driver. | `--verify-runtime`, `--benchmark`, `--render-preview`, and `scripts/verify.sh`. | Commands below connect local file events, index results, native resources, and render evidence. |

The article's Electron-specific examples map to Swift package and actor boundaries. Accounting comments retain the token semantics they explain; correctness is enforced by tests and APIs. This project does not claim Lean/TLA+ proofs or automated desktop interaction coverage.

## Feature map

| User-visible feature | Entry | What establishes it |
| --- | --- | --- |
| Today's usage in the menu bar | Launch | `StatusConfiguration` default/normalization tests |
| Custom menu bar metrics | Gear → Customize menu bar | Production presenter configuration updates and restored private preferences; native component renders |
| Daily/weekly/monthly history | Segmented control and arrows | Calendar/DST, half-open interval and bucket-total tests |
| Cache/cost breakdown | Headline, stacked chart, model rows | Cache/reasoning pricing tests; unknown rates remain unpriced |
| Live local updates | Codex writes a JSONL log | Production monitor → UsageStore → publisher → native button checks, with held-open synthetic logs and no panel |
| Screen-safe panel | Click menu bar item | Geometry invariants and user-confirmed placement |
| Light/dark appearance | System setting | Native 2× synthetic-data renders |
| Source selection and login item | Settings | Store-level source switch/restart/recovery checked; login state refreshes when returning from System Settings. Desktop selection and login authorization remain manual checks |

## Commands

```sh
# Static boundaries, Swift tests, package, and in-process runtime checks
bash scripts/verify.sh

# Real file-event delivery and native asset loading using temporary synthetic logs
"dist/Codex Tally.app/Contents/MacOS/CodexTally" --verify-runtime

# Background CPU/memory sample with the real local index
"dist/Codex Tally.app/Contents/MacOS/CodexTally" --benchmark

# Local JSON report; --no-cache avoids changing the saved index
"dist/Codex Tally.app/Contents/MacOS/CodexTally" --report --no-cache

# Native renders and reproducible product media
"dist/Codex Tally.app/Contents/MacOS/CodexTally" --render-preview .oil-ui/menu-bar-v2/previews --english
uv run --no-project --with pillow python scripts/make-demo.py
```

## Observations and limits

An earlier build on this Apple M2, in a 12.51-second quiet sample with 172 local log files measured 0.00555% of one CPU core and zero report rebuilds or file-event batches. That command includes an offscreen native view and the local index, and excludes desktop compositing. Its resident sample was about 250 MB after a roughly 291 MB index-load peak; memory depends on retained metadata and allocator lifetime. A separate sample of the user-opened app ended around 137 MB. These samples are not directly comparable and are not cross-machine guarantees.

The initial implementation's complete ~4.08 GB scan took about 18.6 seconds in one run. The retained index and targeted reads avoid repeating it in steady state. An initial/rebuilt index, large history, many live sessions, or a cache checkpoint can use more resources than the quiet sample.

Native preview images and the GIF use synthetic records. The GIF is a presentation of native view states, not a desktop recording or a measurement of animation frame rate. The MP4 preserves the presentation at higher visual quality.

The computer-use tool previously rejected access even after user authorization; this pass also timed out resolving the app. An independent reviewer therefore performed a static UX review of native renders. Its freshness-label and cost-label findings were addressed. Automated desktop clicking, hover gestures, preferences persistence through UI, and login-item authorization are not claimed as verified. Store-level preferences are saved and read back in isolated runtime verification. In-process native resources and actual FSEvents were verified separately. The user confirmed that the updated panel no longer extends above the screen.

## Build 4 live-update regression checks

`bash scripts/verify.sh` passed with 18 Swift tests and the packaged runtime check. Three sequential writes to one file, with the writer kept open and no panel ever opened, reached the native button in at most 0.176 seconds in the latest synthetic run. This is an observed local sample, not a latency guarantee. The runtime also checks new nested open logs, switching sources, restart, settings readback, missing-source recovery, rapid date navigation and simulated local day rollover. It asserts unchanged-data refreshes do not rebuild reports.

Direct file watches are capped at 32 descriptors. FSEvents discovers other changes, and a relaxed 60-second common-run-loop timer is the recovery path; older files outside the watch set can take until that recovery check. Notifications are coalesced for 150 ms. No extra per-view timer or continuous polling was added.

## Homebrew distribution

The [v0.2.0 preview release](https://github.com/liangyu-git/codex-tally/releases/tag/v0.2.0) was built and tested by [Release preview CI](https://github.com/liangyu-git/codex-tally/actions/runs/47762339293). Its downloaded DMG and ZIP matched the generated SHA-256 manifest; the DMG checksum and ZIP integrity checks passed. The matching cask is published in [liangyu-git/homebrew-tap](https://github.com/liangyu-git/homebrew-tap).

[Tap CI](https://github.com/liangyu-git/homebrew-tap/actions/runs/47762746398) passed cask style and a real checksum-verified release download. On Homebrew 7.0.18, the documented tap/trust/install sequence installed `codex-tally 0.2.0` into `/Applications/Codex Tally.app`; its ad hoc signature verified. Local `brew audit` was blocked by Homebrew's requirement for newer Command Line Tools than the installed Xcode 26.0.1. That audit is not represented as passed, and developer tools were not changed.

Installation and first launch are separate checks. The quarantined installed app's runtime invocation was blocked by Gatekeeper (exit 137), and the user supplied the “Apple could not verify” dialog. The current preview is not notarized. Its successful CI runtime check does not establish first-launch approval on users' Macs. The preview requires a per-app **Open Anyway** approval in System Settings; installers never disable Gatekeeper or strip quarantine. A paid developer account, a Developer ID Application certificate, and completed Apple notarization are required to remove this distribution blocker. See [Releasing](RELEASING.md) for the prepared signing/notarization path and its unverified credential-dependent part.

A build 4 active sample over 181 local files and about 89,000 retained request records lasted 12.40 seconds. It observed 21 file-event batches, 13 report rebuilds, 5.60% of one CPU core, and about 219 MB resident memory after a roughly 296 MB index-load sample. Warm index loading took 1.26 seconds. The sample ran during ongoing Codex work, includes an offscreen native view, and excludes desktop compositing. It is not comparable to the earlier quiet sample, and the app does not promise negligible memory for large histories.
