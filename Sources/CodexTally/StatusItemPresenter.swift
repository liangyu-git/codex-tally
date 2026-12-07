import AppKit
import Combine
import UsageCore

/// Keeps the menu bar subscribed even when no SwiftUI view is mounted.
@MainActor
final class StatusItemPresenter {
    private var subscription: AnyCancellable?

    init(store: UsageStore, button: NSButton) {
        subscription = store.$statusSummary.combineLatest(store.$statusConfiguration, store.$isLoading, store.$language)
            .combineLatest(store.$lastSync, store.$sourceFound, store.$warnings)
            .sink { [weak button] state, lastSync, sourceFound, warnings in
                guard let button else { return }
                let (summary, configuration, loading, language) = state
                let value = configuration.title(summary: summary)
                let readout = loading ? "…" : sourceFound ? value : "—"
                let title = readout.isEmpty ? "" : (configuration.showsIcon ? "  " : "") + readout
                button.image = configuration.showsIcon ? TallyAssets.glyph("status") : nil
                button.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)])
                let tooltip = Self.tooltip(summary: summary, configuration: configuration, loading: loading,
                                           language: language, lastSync: lastSync, sourceFound: sourceFound, warnings: warnings)
                button.toolTip = tooltip
                button.setAccessibilityValue(tooltip)
            }
    }

    private static func tooltip(summary: UsageSummary, configuration: StatusConfiguration, loading: Bool,
                                language: AppLanguage, lastSync: Date?, sourceFound: Bool, warnings: [String]) -> String {
        let chinese = language.isChinese
        let scope: String
        switch configuration.period {
        case .daily: scope = chinese ? "今日" : "Today"
        case .weekly: scope = chinese ? "本週" : "This week"
        case .monthly: scope = chinese ? "本月" : "This month"
        }
        var lines = ["Codex Tally · " + scope]
        if loading { lines.append(chinese ? "正在索引本機紀錄…" : "Indexing local logs…") }
        else if !sourceFound { lines.append(chinese ? "找不到資料來源；請在設定選擇資料夾。" : "Source not found. Choose a folder in Settings.") }
        else {
            lines.append(DisplayFormat.full(summary.tokens.total) + " tokens")
            for metric in configuration.metrics where metric != .tokens {
                switch metric {
                case .input: lines.append((chinese ? "全部輸入：" : "All input: ") + DisplayFormat.full(summary.tokens.input))
                case .cached: lines.append((chinese ? "快取輸入：" : "Cached input: ") + DisplayFormat.full(summary.tokens.cached))
                case .output: lines.append((chinese ? "輸出：" : "Output: ") + DisplayFormat.full(summary.tokens.output))
                case .requests: lines.append((chinese ? "請求數：" : "Requests: ") + String(summary.requests))
                case .cacheRate: lines.append((chinese ? "快取命中率：" : "Cache hit rate: ") + (summary.tokens.cacheRatio.map { $0.formatted(.percent.precision(.fractionLength(1))) } ?? "—"))
                case .cost:
                    let value = summary.hasPricedUsage || summary.unpricedModels.isEmpty ? DisplayFormat.money(summary.costUSD) : "—"
                    lines.append((chinese ? "API 等值估算：約 " : "API-equivalent estimate: ≈ ") + value)
                    if !summary.unpricedModels.isEmpty { lines.append(chinese ? "估算未包含無費率模型" : "Unpriced models are excluded") }
                    lines.append(chinese ? "並非訂閱帳單或剩餘額度" : "Not subscription charges or remaining quota")
                case .tokens: break
                }
            }
        }
        if warnings.contains("readError") { lines.append(chinese ? "部分紀錄無法讀取；保留上次資料。" : "Some logs are unreadable; previous data is retained.") }
        if let lastSync {
            let formatter = DateFormatter()
            formatter.locale = language.locale
            formatter.dateStyle = .short; formatter.timeStyle = .medium
            lines.append((chinese ? "檢查於 " : "Checked ") + formatter.string(from: lastSync))
        }
        return lines.joined(separator: "\n")
    }
}
