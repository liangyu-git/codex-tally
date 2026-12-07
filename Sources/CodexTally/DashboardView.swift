import AppKit
import Charts
import SwiftUI
import UsageCore

enum TallyStyle {
    static let secondaryText = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSColor(white: dark ? 0.68 : 0.40, alpha: 1)
    })
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark ? NSColor(srgbRed: 0.41, green: 0.77, blue: 0.80, alpha: 1)
                    : NSColor(srgbRed: 0.08, green: 0.49, blue: 0.55, alpha: 1)
    })
    static let cache = Color(red: 0.46, green: 0.73, blue: 0.75)
    static let input = Color(nsColor: NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return dark ? NSColor(srgbRed: 0.14, green: 0.54, blue: 0.60, alpha: 1)
                    : NSColor(srgbRed: 0.08, green: 0.49, blue: 0.55, alpha: 1)
    })
    static let output = Color(red: 0.47, green: 0.50, blue: 0.57)
}

struct DashboardView: View {
    @ObservedObject var store: UsageStore
    let onSettings: () -> Void
    var animateOnAppear = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @Namespace private var periodIndicator
    @State private var modelsExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    periodPicker.padding(.top, 14)
                    dateNavigation.padding(.top, 8)
                    if store.isLoading {
                        loading.padding(.top, 28)
                    } else if !store.sourceFound {
                        missingSource.padding(.top, 36)
                    } else {
                        summary.padding(16)
                            .background(LinearGradient(colors: [TallyStyle.accent.opacity(0.10), TallyStyle.accent.opacity(0.035)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(TallyStyle.accent.opacity(0.10)))
                            .padding(.top, 12)
                        if let warning = store.warnings.first {
                            HStack(alignment: .top, spacing: 7) { TallyGlyph(name: "warning"); Text(store.warningText(warning)) }
                                .font(.system(size: 12)).foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
                        }
                        UsageChartView(store: store).padding(.top, 18)
                        tokenBreakdown.padding(.top, 14)
                        cacheEfficiency.padding(.top, 14)
                        if !store.report.models.isEmpty { modelBreakdown.padding(.top, 16) }
                        if store.report.summary.tokens.total == 0 {
                            Text(store.text("這個期間沒有使用紀錄", "No usage recorded in this period"))
                                .font(.system(size: 13)).foregroundStyle(TallyStyle.secondaryText)
                                .frame(maxWidth: .infinity).padding(.top, 20)
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
                .opacity(!animateOnAppear || appeared ? 1 : 0)
            }
            Divider().opacity(0.5)
            footer
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(TallyStyle.accent)
        .environment(\.locale, store.language.locale)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { appeared = true }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            TallyBrand(size: 34)
            Text("Codex Tally").font(.system(size: 15, weight: .semibold))
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(store.isLoading ? Color.gray : (!store.sourceFound || store.warnings.contains("readError") ? Color.orange : TallyStyle.accent)).frame(width: 5, height: 5)
                Text(monitoringLabel).font(.system(size: 11, weight: .medium)).foregroundStyle(TallyStyle.secondaryText)
            }.help(store.text("監聽本機檔案變更；Codex 寫入後自動更新", "Watches local logs; updates after Codex writes usage"))
            Menu {
                Button { store.refresh() } label: { Label { Text(store.text("重新整理", "Refresh")) } icon: { TallyGlyph(name: "refresh") } }
                    .disabled(store.isRefreshing)
                    .keyboardShortcut("r")
                Button(action: onSettings) { Label { Text(store.text("設定…", "Settings…")) } icon: { TallyGlyph(name: "settings") } }
                    .keyboardShortcut(",")
                Divider()
                Button { NSApp.terminate(nil) } label: { Label { Text(store.text("結束 Codex Tally", "Quit Codex Tally")) } icon: { TallyGlyph(name: "power") } }
                    .keyboardShortcut("q")
            } label: {
                Color.clear.frame(width: 26, height: 28)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .overlay { TallyGlyph(name: "more", size: 17).foregroundStyle(TallyStyle.secondaryText).allowsHitTesting(false) }
                .accessibilityLabel(store.text("更多選項", "More options"))
        }.padding(.horizontal, 20).frame(height: 56)
    }

    private var monitoringLabel: String {
        if store.isLoading { return store.text("索引中", "Indexing") }
        if !store.sourceFound { return store.text("未連接", "No source") }
        if store.warnings.contains("readError") { return store.text("更新受限", "Read issue") }
        return store.text("本機即時", "Live · local")
    }

    private var periodPicker: some View {
        HStack(spacing: 2) {
            ForEach(Array(UsagePeriod.allCases.enumerated()), id: \.element) { index, period in
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { store.period = period }
                } label: {
                    Text(periodLabel(period)).font(.system(size: 13, weight: store.period == period ? .semibold : .regular))
                        .foregroundStyle(store.period == period ? .primary : .secondary)
                        .frame(maxWidth: .infinity).frame(height: 28)
                        .background {
                            if store.period == period {
                                RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor))
                                    .shadow(color: .black.opacity(0.07), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "period", in: periodIndicator)
                            }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                    .accessibilityAddTraits(store.period == period ? .isSelected : [])
            }
        }.padding(3).background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .contain).accessibilityLabel(store.text("統計期間", "Period"))
    }

    private func periodLabel(_ period: UsagePeriod) -> String {
        switch period {
        case .daily: store.text("每日", "Daily")
        case .weekly: store.text("每週", "Weekly")
        case .monthly: store.text("每月", "Monthly")
        }
    }

    private var dateNavigation: some View {
        HStack(spacing: 8) {
            Button { store.move(-1) } label: { TallyGlyph(name: "previous", size: 12).frame(width: 24, height: 26) }
                .accessibilityLabel(store.text("上一個期間", "Previous period"))
            Spacer(minLength: 0)
            Text(store.rangeLabel()).font(.system(size: 13, weight: .medium)).foregroundStyle(TallyStyle.secondaryText)
            if !store.isCurrentPeriod {
                Button(store.text("今天", "Today")) { store.goToToday() }
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(TallyStyle.accent)
            }
            Spacer(minLength: 0)
            Button { store.move(1) } label: { TallyGlyph(name: "next", size: 12).frame(width: 24, height: 26) }
                .disabled(store.isCurrentPeriod).accessibilityLabel(store.text("下一個期間", "Next period"))
        }.buttonStyle(.plain)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(DisplayFormat.compact(store.report.summary.tokens.total))
                    .font(.system(size: 40, weight: .semibold, design: .rounded)).tracking(-1.2)
                    .monospacedDigit().contentTransition(.numericText())
                    .help(DisplayFormat.full(store.report.summary.tokens.total) + " tokens")
                Text("tokens").font(.system(size: 14)).foregroundStyle(TallyStyle.secondaryText)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(store.report.summary.sessions.count)").font(.system(size: 17, weight: .medium)).monospacedDigit()
                    Text(store.text("工作階段", store.report.summary.sessions.count == 1 ? "session" : "sessions")).font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(estimate(store.report.summary)).font(.system(size: 20, weight: .medium)).monospacedDigit()
                    .contentTransition(.numericText())
                Text(store.text("API 等值估算", "API-equivalent estimate"))
                    .font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
            }
            if !store.report.summary.unpricedModels.isEmpty {
                Text(store.text("部分模型無費率，金額未含這些用量", "Unpriced models are excluded from the estimate"))
                    .font(.system(size: 12)).foregroundStyle(.orange)
                    .help(store.report.summary.unpricedModels.sorted().joined(separator: ", "))
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: store.report.summary.tokens.total)
        .accessibilityElement(children: .combine)
        .help(store.text("依本機紀錄及公開費率估算，並非訂閱帳單或剩餘額度。推理 token 已含於輸出。", "Estimated from local logs and public rates, not your subscription bill or remaining quota. Reasoning is included in output."))
    }

    private func estimate(_ summary: UsageSummary) -> String {
        if !summary.unpricedModels.isEmpty && !summary.hasPricedUsage { return store.text("無法估算", "Unpriced") }
        return "≈ " + DisplayFormat.money(summary.costUSD)
    }

    private var tokenBreakdown: some View {
        HStack(alignment: .top, spacing: 0) {
            metric(store.text("輸入 · 未快取", "Input · uncached"), value: store.report.summary.tokens.uncached, color: TallyStyle.input)
            Spacer(minLength: 8)
            metric(store.text("快取輸入", "Cached input"), value: store.report.summary.tokens.cached, color: TallyStyle.cache)
            Spacer(minLength: 8)
            metric(store.text("輸出", "Output"), value: store.report.summary.tokens.output, color: TallyStyle.output)
        }
    }

    private func metric(_ label: String, value: Int64, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 6, height: 6)
                Text(label).font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
            }
            Text(DisplayFormat.compact(value)).font(.system(size: 18, weight: .medium)).monospacedDigit()
                .help(DisplayFormat.full(value))
        }.accessibilityElement(children: .combine)
    }

    private var cacheEfficiency: some View {
        VStack(spacing: 8) {
            HStack {
                Text(store.text("快取命中率", "Cache hit rate")).font(.system(size: 12)).foregroundStyle(TallyStyle.secondaryText)
                Spacer()
                Text(store.report.summary.tokens.cacheRatio.map { $0.formatted(.percent.precision(.fractionLength(1))) } ?? "—")
                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(TallyStyle.accent.opacity(0.09))
                    Capsule().fill(TallyStyle.cache).frame(width: geometry.size.width * (store.report.summary.tokens.cacheRatio ?? 0))
                }
            }.frame(height: 4)
        }.help(store.text("快取輸入 ÷ 全部輸入；快取不會額外加入總 token", "Cached input ÷ all input. Cached tokens are not added to the total twice."))
    }

    private var modelBreakdown: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { modelsExpanded.toggle() }
            } label: {
                HStack(spacing: 7) {
                    TallyGlyph(name: "next", size: 10).rotationEffect(.degrees(modelsExpanded ? 90 : 0))
                    Text(store.text("模型分布", "Models")).font(.system(size: 12, weight: .medium))
                    Text("\(store.report.models.count)").font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
                    Spacer()
                    Text("\(store.report.summary.requests) " + store.text("筆請求", store.report.summary.requests == 1 ? "request" : "requests"))
                        .font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
                }.contentShape(Rectangle()).padding(.vertical, 3)
            }.buttonStyle(.plain)
                .accessibilityValue(modelsExpanded ? store.text("已展開", "Expanded") : store.text("已收合", "Collapsed"))
            if modelsExpanded { ForEach(store.report.models) { model in
                HStack(spacing: 10) {
                    Text(model.model).font(.system(size: 12, weight: .medium, design: .monospaced))
                        .lineLimit(1).truncationMode(.middle).help(model.model)
                    Spacer(minLength: 6)
                    Text(DisplayFormat.compact(model.summary.tokens.total)).font(.system(size: 12)).monospacedDigit()
                    Text(estimate(model.summary)).font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
                        .monospacedDigit().frame(minWidth: 65, alignment: .trailing)
                }
            } }
        }
    }

    private var loading: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("—").font(.system(size: 46, weight: .semibold, design: .rounded)).foregroundStyle(TallyStyle.secondaryText)
            VStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text(store.text("正在建立本機用量索引", "Indexing local usage"))
                    .font(.system(size: 14, weight: .medium))
                Text(store.text("首次需要掃描歷史紀錄，之後只讀取新增內容。", "The first scan reads your history. Later updates read only new content."))
                    .font(.system(size: 12)).foregroundStyle(TallyStyle.secondaryText).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity).frame(height: 220)
        }
    }

    private var missingSource: some View {
        ContentUnavailableView {
            Label { Text(store.text("找不到 Codex 紀錄", "No Codex logs found")) } icon: { TallyGlyph(name: "folder", size: 28) }
        } description: {
            Text(store.text("使用 Codex 後會自動讀取 ~/.codex。也可以指定其他資料夾。", "Logs are read from ~/.codex after you use Codex. You can also choose another folder."))
        } actions: {
            Button(store.text("選擇資料來源", "Choose source")) { onSettings() }.buttonStyle(.borderedProminent)
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            TallyGlyph(name: "privacy", size: 12)
            Text(store.text("資料留在本機", "On-device only")).font(.system(size: 11))
            Spacer()
            if store.isRefreshing {
                Text(store.text("檢查中…", "Checking…")).font(.system(size: 11))
            } else if let lastSync = store.lastSync {
                (Text(store.text("檢查於 ", "Checked ")) + Text(lastSync, style: .time)).font(.system(size: 11)).monospacedDigit()
                    .help(store.text("上次檢查紀錄的時間", "Last time local logs were checked"))
            }
            Button { store.refresh() } label: { TallyGlyph(name: "refresh", size: 13).frame(width: 22, height: 26) }
                .buttonStyle(.plain).disabled(store.isRefreshing)
                .accessibilityLabel(store.text("重新整理", "Refresh"))
            Button(action: onSettings) { TallyGlyph(name: "settings", size: 14).frame(width: 22, height: 26) }
                .buttonStyle(.plain).accessibilityLabel(store.text("設定", "Settings"))
        }.foregroundStyle(TallyStyle.secondaryText).padding(.horizontal, 20).frame(height: 40)
    }
}

private struct ChartSegment: Identifiable {
    let date: Date
    let end: Date
    let kind: String
    let tokens: Int64
    var id: String { "\(date.timeIntervalSince1970)-\(kind)" }
}

struct UsageChartView: View {
    @ObservedObject var store: UsageStore
    @State private var selected: Date?
    @Environment(\.colorScheme) private var colorScheme

    private var segments: [ChartSegment] {
        store.report.buckets.flatMap { bucket in
            [("input", bucket.summary.tokens.uncached), ("cache", bucket.summary.tokens.cached), ("output", bucket.summary.tokens.output)].map {
                ChartSegment(date: bucket.interval.start, end: bucket.interval.end, kind: $0.0, tokens: $0.1)
            }
        }
    }
    private var activeBucket: UsageBucket? {
        guard let selected else { return nil }
        return store.report.buckets.first { selected >= $0.interval.start && selected < $0.interval.end }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(store.text("用量分布", "Usage over time")).font(.system(size: 12, weight: .medium)).foregroundStyle(TallyStyle.secondaryText)
                Spacer()
                Text(store.period == .daily ? store.text("每小時", "Hourly") : store.text("每日", "Daily"))
                    .font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
            }
            chart
            .frame(height: 140)
            .onChange(of: store.period) { _, _ in selected = nil }
            .onChange(of: store.anchor) { _, _ in selected = nil }
        }
    }

    private var chart: some View {
        Chart { bars; selectionRule }
            .chartForegroundStyleScale(domain: ["input", "cache", "output"], range: [TallyStyle.input, TallyStyle.cache, TallyStyle.output])
            .chartLegend(.hidden)
            .chartXScale(domain: store.report.interval.start...store.report.interval.end)
            .chartYScale(domain: 0...maximumY)
            .chartXAxis { horizontalAxis }
            .chartYAxis { verticalAxis }
            .chartOverlay { proxy in hoverOverlay(proxy) }
    }

    private var maximumY: Double {
        max(1, Double(store.report.buckets.map { $0.summary.tokens.total }.max() ?? 0) * 1.12)
    }

    @ChartContentBuilder private var bars: some ChartContent {
        ForEach(segments) { segment in
            BarMark(x: .value("Time", segment.date, unit: store.period == .daily ? .hour : .day),
                    y: .value("Tokens", Double(segment.tokens)), width: .ratio(0.78))
                .foregroundStyle(by: .value("Kind", segment.kind))
                .cornerRadius(2)
                .opacity(activeBucket == nil || activeBucket?.id == segment.date ? 1 : 0.4)
                .accessibilityLabel(label(for: segment.date))
                .accessibilityValue("\(segment.kind): \(DisplayFormat.full(segment.tokens)) tokens")
        }
    }

    @ChartContentBuilder private var selectionRule: some ChartContent {
        if let bucket = activeBucket {
            RuleMark(x: .value("Selected", bucket.interval.start.addingTimeInterval(bucket.interval.duration / 2)))
                .foregroundStyle(.secondary.opacity(0.45)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                    tooltip(bucket)
                }
        }
    }

    @AxisContentBuilder private var horizontalAxis: some AxisContent {
        AxisMarks(values: .stride(by: store.period == .daily ? .hour : .day,
                                 count: store.period == .daily ? 6 : (store.period == .weekly ? 1 : 7))) { value in
            AxisValueLabel {
                if let date = value.as(Date.self) {
                    Text(axisLabel(date)).font(.system(size: 11)).foregroundStyle(axisColor)
                }
            }
        }
    }

    @AxisContentBuilder private var verticalAxis: some AxisContent {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3])).foregroundStyle(.secondary.opacity(0.18))
            AxisValueLabel {
                if let number = value.as(Double.self) {
                    Text(DisplayFormat.compact(Int64(number))).font(.system(size: 11)).foregroundStyle(axisColor)
                }
            }
        }
    }

    private var axisColor: Color { colorScheme == .dark ? Color(white: 0.65) : Color(white: 0.43) }

    private func hoverOverlay(_ proxy: ChartProxy) -> some View {
        GeometryReader { geometry in
            Rectangle().fill(.clear).contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        if let frame = proxy.plotFrame {
                            let x = location.x - geometry[frame].origin.x
                            selected = x >= 0 && x <= geometry[frame].width ? proxy.value(atX: x, as: Date.self) : nil
                        }
                    case .ended: selected = nil
                    }
                }
        }
    }

    private func axisLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = store.language.locale
        formatter.dateFormat = store.period == .daily ? "HH" : (store.period == .weekly ? "EEEEE" : "d")
        return formatter.string(from: date)
    }
    private func label(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = store.language.locale
        formatter.dateFormat = store.period == .daily ? "HH:mm" : "MMM d, EEE"
        return formatter.string(from: date)
    }
    private func tooltip(_ bucket: UsageBucket) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label(for: bucket.interval.start)).font(.system(size: 11, weight: .semibold))
            tooltipRow(store.text("輸入", "Input"), bucket.summary.tokens.uncached)
            tooltipRow(store.text("快取", "Cached"), bucket.summary.tokens.cached)
            tooltipRow(store.text("輸出", "Output"), bucket.summary.tokens.output)
        }.padding(10).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.08)))
    }
    private func tooltipRow(_ name: String, _ value: Int64) -> some View {
        HStack(spacing: 16) { Text(name).foregroundStyle(TallyStyle.secondaryText); Spacer(minLength: 0); Text(DisplayFormat.compact(value)).monospacedDigit() }
            .font(.system(size: 11)).frame(width: 135)
    }
}
