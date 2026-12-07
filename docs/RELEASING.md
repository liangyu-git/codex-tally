# Releasing Codex Tally

The application source lives in [codex-tally](https://github.com/liangyu-git/codex-tally). Its Homebrew cask lives in [homebrew-tap](https://github.com/liangyu-git/homebrew-tap). The cask downloads a versioned DMG from GitHub Releases and pins its SHA-256 digest.

## Prepare a preview

1. Update the version and build number in `packaging/Info.plist`, and keep the Settings version label in sync.
2. Run `bash scripts/verify.sh` and review the changes. Use Conventional Commits, such as `feat: add …` or `fix: update …`.
3. Push the reviewed commit, then create and push its matching tag:

   ```sh
   git tag v0.2.0
   git push origin v0.2.0
   ```

The **Release preview** workflow tests the app, builds an Apple Silicon DMG and ZIP, verifies background updates, and creates a **draft** prerelease. The tag must match `CFBundleShortVersionString`. Publishing remains a deliberate maintainer step.

Only the workflow's repository-scoped `GITHUB_TOKEN` is needed. Do not add a personal token, image-generation key, signing key, or private local configuration to the repository. Developer ID signing and notarization are not configured in this preview workflow.

## Publish and update Homebrew

1. Inspect the draft release and download its assets. Verify the DMG/ZIP against `SHA256SUMS.txt`. Add user-facing release notes, including supported macOS and architecture, changes, and the current ad hoc signing/notarization status.
2. Publish the prerelease. Leave its versioned asset bytes unchanged after publication, since the cask pins their digest.
3. Download the generated `codex-tally.rb` release asset into the tap repository's `Casks/` directory. Use the generated cask from the same release, not a locally rebuilt DMG with a different checksum.
4. In the tap, run `brew style --cask liangyu-git/tap/codex-tally`, `brew audit --cask liangyu-git/tap/codex-tally`, and `brew fetch --cask liangyu-git/tap/codex-tally`. Commit and push the cask after these pass.

On Homebrew 7 or newer, first run `brew tap liangyu-git/tap` and `brew trust --cask liangyu-git/tap/codex-tally`. Trust the specific cask rather than every package in the tap. Older Homebrew versions do not need the trust command. Users can then install or upgrade:

```sh
brew install --cask liangyu-git/tap/codex-tally
brew upgrade --cask liangyu-git/tap/codex-tally
```

The tap is maintained separately, so no cross-repository write token is required by the app's workflow. The preview cask skips automated livecheck; maintainers update it from each verified release.

The current cask supports Apple Silicon and macOS 14 or later. Standard uninstall preserves preferences and the usage index; `brew uninstall --cask --zap codex-tally` also removes those app-owned files. Neither operation removes Codex's own logs.

This is an upstream tap, not inclusion in Homebrew's official cask repository. Official inclusion requires satisfying Homebrew's current acceptance and Gatekeeper checks. Public Developer ID signing and Apple notarization are the next step toward a smoother first launch; do not disable Gatekeeper or remove quarantine in installation scripts.
