# 建立 Codex Tally 的 GitHub repository

本指南列出 Codex Tally repository 的建議設定，供維護者建立或核對 GitHub 設定。

| 欄位 | 建議值 |
| --- | --- |
| Repository name | `codex-tally` |
| Description | `A native macOS menu bar app for live Codex usage, token analytics, and API cost estimates. Local-first and open source.` |
| Visibility | Public |
| Hash algorithm | SHA-1 (`sha1`) |
| Default branch | `main` |
| Add README | 關閉；本機已有英文與繁體中文 README |
| Add .gitignore | None；本機已有 Swift、產物與私人設定的忽略規則 |
| Choose a license | None；本機已附 MIT LICENSE，推送後 GitHub 可辨識 |
| Template repository | 關閉 |
| Homepage | 先留白；有正式產品網頁再填 |

GitHub 現在支援 SHA-256 repository 的預覽功能。此專案的本機 Git object format 已確認為 `sha1`；維持 SHA-1 可直接推送，並保留現有 Git 工具的相容性。GitHub 說明此選擇建立後不能更改，因此這次建議選 SHA-1。不要重新初始化或轉換本機 `.git`。

官方依據：[GitHub 建立 repository API 的 hash_algorithm 欄位](https://docs.github.com/en/rest/repos/repos#create-a-repository-for-the-authenticated-user)（2026-12-07 查閱）。

建立後可在 About 加入：

```text
macos swift swiftui codex menu-bar token-usage local-first
```

## 功能與協作設定

- 開啟 Issues；Wiki、Projects、Discussions 可先關閉，減少維護入口。
- 開啟 Actions。現有 workflow 是 `macOS checks`，權限已設為 `contents: read`。
- 允許 squash merge，合併後自動刪除分支。
- 有第一個 commit 和一次成功 CI 後，可為 `main` 建立 ruleset：要求 PR、`check` 通過，禁止 force push 與刪除分支。單人開發是否要求第二人 review 可依協作情況調整。
- 不需要 OpenAI API key 或其他 runtime secrets。圖示已隨原始碼附上；API key 保持在專案外。

## 第一版 Release

目前版本：`0.2.0`，build `4`。可先發佈為 `v0.2.0` pre-release。

附加 `dist/` 中的 DMG 與 app ZIP，對應檔名為 `Codex-Tally-macOS-arm64`。目前這台 Mac 產生 Apple Silicon 版本；Intel 版本應另行建置及驗證後再提供，不能只改檔名。

Release 說明需明確寫出：macOS 14+、目前為 ad hoc 簽署、尚未完成 Developer ID 簽署及 Apple notarization。不要宣稱已通過 Apple 公證。

建議另附 SHA-256 下載校驗碼；它用於驗證發佈檔案，與上面的 Git repository hash algorithm 是兩個不同用途：

```sh
shasum -a 256 dist/Codex-Tally-macOS-arm64.dmg dist/Codex-Tally-macOS-arm64.zip
```

建立 GitHub repository 時保留空白初始內容，讓本機現成的 README、LICENSE 和 `.gitignore` 隨第一次 push 一起進去，避免兩邊各有獨立的初始 commit。
