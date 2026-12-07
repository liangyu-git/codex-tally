# Third-party notices

## LiteLLM pricing data

`Sources/UsageCore/Resources/pricing.json` is a filtered snapshot of the public LiteLLM pricing dataset:

https://github.com/BerriAI/litellm/blob/main/model_prices_and_context_window.json

The snapshot date and source are embedded in that file and visible in the app. LiteLLM is licensed under the MIT License. Its upstream license is reproduced in `LICENSES/LiteLLM-MIT.txt`.

## System frameworks and generated artwork

SwiftUI, AppKit, Swift Charts, CoreServices and ServiceManagement are Apple system technologies.

The app icon and twelve application glyphs were generated with OpenAI's `gpt-image-2` API, then cropped, normalized and optimized locally. Prompts are kept under `assets/prompts/`. Runtime images live in `Sources/CodexTally/Resources/` and are included under the project's MIT license. The app does not call an image API or require a key at runtime. The icon pack is original and does not use CleanMyMac or OpenAI brand artwork.

## ccusage

The product was inspired by [ccusage's Codex documentation](https://ccusage.com/guide/codex/). No ccusage source code is included. Codex Tally's parser is an independent implementation and does not claim exact reporting parity.
