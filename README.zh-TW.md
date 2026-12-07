# Codex Tally

**你的 Codex 用量，隨手可見。**

macOS 原生選單列 App。查看 token、快取效率與清楚標示的 API 等值估算金額；需要細節時點開，工作時安靜待在選單列。

[English](README.md) · [驗證與功能地圖](docs/VERIFICATION.md) · [參與貢獻](CONTRIBUTING.md) · [MIT 授權](LICENSE)

![Codex Tally 日週月圖表與選單列自訂](docs/assets/demo.gif)

**macOS 14+** · **SwiftUI／Swift Charts** · **資料留在本機** · **無須 API key**

示範 GIF 為 **1280 × 1040、20 fps**，使用原生介面與合成用量資料。[高清 MP4](docs/assets/demo.mp4) · [靜態預覽](docs/assets/poster.png)

## 一眼看懂，用量有跡可循

| 選單列 | 點開之後 |
| --- | --- |
| 預設顯示今日總 token | 日／週／月切換 |
| 最多自選三種數字 | 未快取輸入、快取、輸出堆疊圖 |
| 今日、本週或本月 | 模型明細與估算金額 |
| 圖示開關、精簡或完整數字 | 歷史日期與滑鼠明細 |
| 面板關閉時仍自動更新 | 深淺色模式、減少動態效果 |

可選總 token、估算金額、全部輸入、快取輸入、輸出、請求數、快取命中率。選單列的期間獨立保存，瀏覽歷史圖表時仍可保留今日用量。滑鼠停在選單列數字可看完整數值、統計期間與上次檢查時間；精簡數字會四捨五入，關閉即可保留每一位。金額旁的 `*` 表示估算未包含無費率模型。

## 安裝

### 使用 Homebrew

Homebrew 7 以上首次安裝，先加入 tap 並信任這個 cask：

```sh
brew tap liangyu-git/tap
brew trust --cask liangyu-git/tap/codex-tally
brew install --cask liangyu-git/tap/codex-tally
```

較舊的 Homebrew 可省略 `brew trust` 這一行。專案的 [Homebrew tap](https://github.com/liangyu-git/homebrew-tap) 會安裝已封裝的 App。適用 **Apple Silicon、macOS 14+**，不需要 Xcode 或 API key。從「應用程式」開啟 **Codex Tally** 後，就會出現在選單列。

目前預覽版採 ad hoc 簽章，尚未完成 Apple 公證。若看到「Apple 無法驗證 Codex Tally」：

1. 先按 **Done／完成**。
2. 開啟「**系統設定 → 隱私權與安全性**」，向下捲到「安全性」。
3. 找到 Codex Tally，按 **Open Anyway／強制打開**，再確認開啟。

新版預覽 App 可能需要再次允許。這只針對此 App；安裝程序不會關閉 Gatekeeper 或移除隔離標記。使用或從原始碼編譯都不需要付費 Apple 開發者帳號。

```sh
brew upgrade --cask liangyu-git/tap/codex-tally
brew uninstall --cask codex-tally
```

一般解除安裝會保留設定與本機用量索引。

### 拖曳安裝

1. 從 [Releases](https://github.com/liangyu-git/codex-tally/releases) 下載 Apple Silicon 的 DMG。Intel Mac 可依下方步驟從原始碼編譯。
2. 把 **Codex Tally** 拖進 **Applications**，再開啟 App。
3. 點右上方選單列的長條圖圖示。**Dock 不會出現圖示。**

點齒輪即可自訂顯示項目、切換語言、選擇資料來源或設定登入時啟動。

目前為本機 ad hoc 簽章的預覽版本，尚未設定 Developer ID 簽章與 Apple 公證。已封裝的 App 不需要 Xcode 或其他執行環境。

### 從原始碼安裝

需要 **Xcode 16+／Swift 6**。下載或 clone 專案後，在專案資料夾執行：

```sh
bash scripts/install.sh
```

會編譯並安裝到 `~/Applications`，完成後開啟 App，不需要管理員權限。可以用 `TALLY_INSTALL_DIR` 指定安裝位置，或加上 `--no-open` 先不啟動。

只想產出 App、ZIP 與拖曳安裝的 DMG：

```sh
bash scripts/build-app.sh
```

產物放在 `dist/`。可用 `TALLY_ARCH=arm64` 或 `TALLY_ARCH=x86_64` 指定架構。專案不依賴第三方 Swift 套件。

## 效能：有變化才工作

使用 macOS **FSEvents** 探索檔案，並直接監聽最近修改的最多 32 個紀錄檔，因此 Codex 保持檔案開啟、持續寫入時也能更新。150 毫秒內的事件會合併，只讀取受影響檔案的新內容；每 60 秒的低頻檢查補足漏失事件與直接監聽範圍外的舊檔。

解析與聚合放在背景 actor；統計按資料版本與期間快取，資料不變就不重算；一般依時間新增的請求也不必重新排序全部歷史。面板在開啟時建立，關閉後釋放圖表視圖。

一次 Apple M2 的 **12.5 秒安靜狀態**樣本中，原生離屏介面加上 172 個本機紀錄檔的索引約使用 **單核心 0.006% CPU**，期間沒有檔案事件與統計重算。首次掃描與持續寫入時會使用更多資源；這是本機觀察，[驗證方式與限制另有記錄](docs/VERIFICATION.md)。

## 隱私與數字

- 預設讀取 `~/.codex/sessions/`、`archived_sessions/`，也可自訂資料夾。
- 無須登入、不讀取登入憑證、不修改原始紀錄、不上傳對話、沒有遙測。
- 索引存放在使用者專屬的 `~/Library/Application Support/CodexTally/`。
- 圖示已經隨 App 封裝；使用或編譯 App 都不需要生圖金鑰。

總 token＝輸入＋輸出。快取已含於輸入，推理已含於輸出，不會額外重算。

**金額為公開 API 費率的等值估算，不是 ChatGPT 訂閱帳單，也不是剩餘額度。** 未知模型費率會另外標示，費率快照日期可在設定查看。

目前支援未壓縮的 `.jsonl`；壓縮檔會提示未納入。更新發生在 Codex 寫入紀錄後，通常是請求完成時。歷史費率、模型別名、缺少的壓縮用量、舊式分支紀錄及自訂服務商，可能與帳單或 ccusage 不同。索引資源需求會隨保留紀錄增加。

## 驗證與開源

```sh
bash scripts/verify.sh
```

依序執行架構與資源檢查、Swift 測試、App 打包，以及原生資源與檔案事件更新驗證。

維護者可參考[發佈指南](docs/RELEASING.md)，產生通過驗證的安裝包並更新 Homebrew cask。

App 圖示與操作圖示由 `gpt-image-2` API 生成後最佳化，原始[提示詞](assets/prompts/)隨專案提供。開源採 MIT 授權；本專案與 OpenAI、ccusage、MacPaw 沒有隸屬關係。
