import AppKit
import Combine
import SwiftUI
import UsageCore

enum AppLanguage: String, CaseIterable {
    case system, traditionalChinese, english
    var name: String {
        switch self { case .system: "跟隨系統 / System"; case .traditionalChinese: "繁體中文"; case .english: "English" }
    }
    var isChinese: Bool {
        self == .traditionalChinese || (self == .system && Locale.preferredLanguages.first?.hasPrefix("zh") == true)
    }
    var locale: Locale { Locale(identifier: isChinese ? "zh_TW" : "en_US") }
}

@MainActor
final class UsageStore: ObservableObject {
    @Published var period: UsagePeriod = .daily {
        didSet { persist(period.rawValue, key: "period"); updateReports() }
    }
    @Published var anchor = Date() { didSet { updateReports() } }
    @Published var language: AppLanguage = .system {
        didSet { persist(language.rawValue, key: "language") }
    }
    @Published var statusConfiguration = StatusConfiguration() {
        didSet {
            if let data = try? JSONEncoder().encode(statusConfiguration.normalized()) { persist(data, key: "statusConfiguration") }
            updateReports()
        }
    }
    @Published private(set) var sourcePaths: [String]
    @Published private(set) var report: UsageReport
    @Published private(set) var statusSummary = UsageSummary()
    @Published private(set) var isLoading = true
    @Published private(set) var isRefreshing = false
    @Published private(set) var sourceFound = true
    @Published private(set) var fileCount = 0
    @Published private(set) var warnings: [String] = []
    @Published private(set) var lastSync: Date?
    private var engine: UsageEngine
    private let defaults: UserDefaults
    private let clock: () -> Date
    private var monitor: UsageMonitor?
    private var isPreview = false
    private var previewEvents: [UsageEvent] = []
    private var pendingRefresh = false
    private var pendingRebuild = false
    private var pendingFullScan = false
    private var pendingFileChanges = Set<String>()
    private var generation: UInt64 = 0
    private var displayedRevision: UInt64?
    private var displayedInterval: DateInterval?
    private var displayedStatusInterval: DateInterval?
    private var followsCurrentPeriod = true
    private var previewNow: Date?
    let pricing = PricingCatalog.bundled

    init(cacheURL: URL? = nil, defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        clock = now
        sourcePaths = defaults.stringArray(forKey: "sourcePaths") ?? LogIndex.defaultSources
        let cache = cacheURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CodexTally/usage-index-v1.json")
        engine = UsageEngine(cacheURL: cache)
        anchor = now()
        report = .make(events: [], period: .daily, anchor: now(), pricing: .bundled)
        period = UsagePeriod(rawValue: defaults.string(forKey: "period") ?? "daily") ?? .daily
        language = AppLanguage(rawValue: defaults.string(forKey: "language") ?? "system") ?? .system
        statusConfiguration = Self.savedStatusConfiguration(defaults: defaults)
    }

    convenience init(previewEvents: [UsageEvent], anchor: Date, period: UsagePeriod) {
        self.init()
        isPreview = true
        followsCurrentPeriod = false
        previewNow = anchor.addingTimeInterval(12 * 3600)
        sourcePaths = ["~/.codex"]
        statusConfiguration = .init()
        self.previewEvents = previewEvents
        self.anchor = anchor
        self.period = period
        language = .traditionalChinese
        isLoading = false
        fileCount = 24
        lastSync = Date()
        updateReports()
    }

    private static func savedStatusConfiguration(defaults: UserDefaults) -> StatusConfiguration {
        if let data = defaults.data(forKey: "statusConfiguration"),
           let configuration = try? JSONDecoder().decode(StatusConfiguration.self, from: data) { return configuration.normalized() }
        switch defaults.string(forKey: "statusDisplay") {
        case "cost": return .init(metrics: [.cost])
        case "icon": return .init(metrics: [])
        default: return .init()
        }
    }

    private func persist(_ value: Any, key: String) {
        if !isPreview { defaults.set(value, forKey: key) }
    }

    func start() {
        guard monitor == nil else { return }
        let monitor = UsageMonitor { [weak self] changed in self?.refresh(changedFiles: changed) }
        self.monitor = monitor
        monitor.start(paths: sourcePaths)
        refresh()
    }

    func stop() { monitor?.stop(); monitor = nil }
    func text(_ chinese: String, _ english: String) -> String { language.isChinese ? chinese : english }

    func refresh(rebuild: Bool = false, changedFiles: Set<String>? = nil) {
        guard !isPreview else { return }
        if isRefreshing {
            pendingRefresh = true; pendingRebuild = pendingRebuild || rebuild
            if let changedFiles { pendingFileChanges.formUnion(changedFiles) } else { pendingFullScan = true }
            return
        }
        isRefreshing = true
        let paths = sourcePaths
        Task {
            let status = await engine.refresh(paths: paths, rebuild: rebuild, changedFiles: changedFiles)
            if paths == sourcePaths {
                monitor?.updateWatchedFiles(status.watchPaths)
                if fileCount != status.fileCount { fileCount = status.fileCount }
                if sourceFound != status.sourceFound { sourceFound = status.sourceFound }
                if warnings != status.warnings { warnings = status.warnings }
                lastSync = status.checkedAt
                if followsCurrentPeriod, !isCurrentPeriod { anchor = clock() }
                updateReports()
            } else { pendingRefresh = true; pendingFullScan = true }
            isRefreshing = false
            if pendingRefresh {
                let rebuild = pendingRebuild
                let changes = pendingFullScan ? nil : pendingFileChanges
                pendingRefresh = false; pendingRebuild = false
                pendingFullScan = false; pendingFileChanges = []
                refresh(rebuild: rebuild, changedFiles: changes)
            }
        }
    }

    private func updateReports() {
        generation &+= 1
        if isPreview {
            report = .make(events: previewEvents, period: period, anchor: anchor, pricing: pricing)
            statusSummary = report.summary
            return
        }
        let request = generation
        let period = period, anchor = anchor, statusPeriod = statusConfiguration.period, now = clock()
        Task {
            let snapshot = await engine.snapshot(period: period, anchor: anchor, statusPeriod: statusPeriod, now: now)
            guard !isPreview, request == generation else { return }
            let statusInterval = statusPeriod.interval(containing: now)
            if displayedRevision != snapshot.revision || displayedInterval != snapshot.report.interval || displayedStatusInterval != statusInterval {
                report = snapshot.report
                statusSummary = snapshot.statusSummary
                displayedRevision = snapshot.revision
                displayedInterval = snapshot.report.interval
                displayedStatusInterval = statusInterval
            }
            isLoading = false
        }
    }

    func applySources(_ paths: [String]) {
        let cleaned = Array(Set(paths.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
        guard !cleaned.isEmpty else { return }
        sourcePaths = cleaned
        persist(cleaned, key: "sourcePaths")
        monitor?.start(paths: cleaned)
        isLoading = true
        refresh()
    }

    func setMetric(_ metric: StatusMetric, enabled: Bool) {
        var configuration = statusConfiguration
        if enabled { if configuration.metrics.count < 3 { configuration.metrics.append(metric) } }
        else { configuration.metrics.removeAll { $0 == metric } }
        statusConfiguration = configuration.normalized()
    }

    func move(_ amount: Int) {
        let next = period.shifted(anchor, by: amount)
        let now = previewNow ?? clock()
        guard period.interval(containing: next).start <= period.interval(containing: now).start else { return }
        let interval = period.interval(containing: next)
        followsCurrentPeriod = now >= interval.start && now < interval.end
        anchor = next
    }
    func goToToday() { followsCurrentPeriod = true; anchor = previewNow ?? clock() }
    var isCurrentPeriod: Bool {
        let now = previewNow ?? clock(), interval = period.interval(containing: anchor)
        return now >= interval.start && now < interval.end
    }

    func rangeLabel() -> String {
        let formatter = DateFormatter()
        formatter.locale = language.locale
        switch period {
        case .daily:
            formatter.setLocalizedDateFormatFromTemplate("MMM d EEE")
            return formatter.string(from: report.interval.start)
        case .weekly:
            formatter.setLocalizedDateFormatFromTemplate("MMM d")
            return formatter.string(from: report.interval.start) + " – " + formatter.string(from: report.interval.end.addingTimeInterval(-1))
        case .monthly:
            formatter.setLocalizedDateFormatFromTemplate("y MMMM")
            return formatter.string(from: report.interval.start)
        }
    }

    func metricName(_ metric: StatusMetric) -> String {
        switch metric {
        case .tokens: text("總 token", "Total tokens")
        case .cost: text("API 等值估算", "API cost estimate")
        case .input: text("全部輸入", "All input")
        case .cached: text("快取輸入", "Cached input")
        case .output: text("輸出", "Output")
        case .requests: text("請求數", "Requests")
        case .cacheRate: text("快取命中率", "Cache hit rate")
        }
    }

    func warningText(_ warning: String) -> String {
        switch warning {
        case "readError": text("部分紀錄無法讀取；保留上次資料。", "Some logs could not be read. Previous data is retained.")
        case "cacheError": text("索引無法儲存；目前統計仍可使用。", "Index could not be saved. Current metrics are available.")
        case "compressedLogs": text("壓縮紀錄未納入，目前統計 .jsonl 檔案。", "Compressed logs excluded; .jsonl files are included.")
        default: text("略過格式不完整的紀錄。", "Some malformed records were skipped.")
        }
    }
}

enum DisplayFormat {
    static func compact(_ value: Int64) -> String {
        let magnitude = abs(Double(value))
        let scale: (Double, String) = magnitude >= 1e9 ? (1e9, "B") : magnitude >= 1e6 ? (1e6, "M") : magnitude >= 1e3 ? (1e3, "K") : (1, "")
        if scale.1.isEmpty { return String(value) }
        return (Double(value) / scale.0).formatted(.number.precision(.fractionLength(0...2))) + scale.1
    }
    static func money(_ value: Double) -> String {
        value.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")).precision(.fractionLength(2)))
    }
    static func full(_ value: Int64) -> String { value.formatted(.number.grouping(.automatic)) }
}
