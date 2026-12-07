import SwiftUI
import UsageCore

struct StatusCustomizationView: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                if store.statusConfiguration.showsIcon { TallyGlyph(name: "status", size: 17) }
                Text(store.statusConfiguration.title(summary: store.statusSummary))
                    .font(.system(size: 13, weight: .medium, design: .monospaced)).lineLimit(1)
                    .help(store.statusConfiguration.title(summary: store.statusSummary))
                Spacer(minLength: 4)
                Text(store.text("即時預覽", "Live preview")).font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
            }.padding(12).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
            HStack(spacing: 4) {
                ForEach(UsagePeriod.allCases, id: \.self) { period in
                    Button { store.statusConfiguration.period = period } label: {
                        Text(periodName(period)).font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(store.statusConfiguration.period == period ? TallyStyle.accent.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain).accessibilityAddTraits(store.statusConfiguration.period == period ? .isSelected : [])
                }
            }.padding(3).background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9))
            LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 8) {
                ForEach(StatusMetric.allCases, id: \.self) { metric in
                    let selected = store.statusConfiguration.metrics.contains(metric)
                    Button { store.setMetric(metric, enabled: !selected) } label: {
                        HStack(spacing: 8) { indicator(selected); Text(store.metricName(metric)).font(.system(size: 12)); Spacer(minLength: 0) }
                            .padding(9).contentShape(Rectangle())
                            .background(selected ? TallyStyle.accent.opacity(0.08) : .primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain)
                        .disabled(!selected && store.statusConfiguration.metrics.count >= 3)
                        .opacity(!selected && store.statusConfiguration.metrics.count >= 3 ? 0.4 : 1)
                        .accessibilityValue(selected ? store.text("已選取", "Selected") : store.text("未選取", "Not selected"))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            HStack {
                option(store.text("顯示圖示", "Show icon"), selected: store.statusConfiguration.showsIcon) {
                    var configuration = store.statusConfiguration
                    configuration.showsIcon.toggle()
                    store.statusConfiguration = configuration.normalized()
                }.disabled(store.statusConfiguration.metrics.isEmpty)
                    .help(store.text("至少保留圖示或一種數字。", "Keep an icon or at least one metric visible."))
                Spacer()
                option(store.text("精簡數字", "Compact numbers"), selected: store.statusConfiguration.compactNumbers) { store.statusConfiguration.compactNumbers.toggle() }
                    .help(store.text("縮寫會四捨五入；關閉即可顯示完整數值。選單列提示一律提供完整數字。", "Abbreviations are rounded. Turn off for exact values; menu bar tooltips always include exact numbers."))
            }
            HStack(alignment: .firstTextBaseline) {
                Text(store.text("最多 3 項，依勾選順序顯示。", "Up to 3, in selection order."))
                    .font(.system(size: 11)).foregroundStyle(TallyStyle.secondaryText)
                Spacer()
                Button(store.text("還原預設", "Reset")) { store.statusConfiguration = .init() }
                    .font(.system(size: 11)).buttonStyle(.plain).foregroundStyle(TallyStyle.accent)
            }
        }.tint(TallyStyle.accent)
    }

    private func indicator(_ selected: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3).fill(selected ? TallyStyle.accent.opacity(0.16) : .clear)
            RoundedRectangle(cornerRadius: 3).strokeBorder(selected ? TallyStyle.accent : TallyStyle.secondaryText.opacity(0.45), lineWidth: 1)
            if selected { TallyGlyph(name: "check", size: 10).foregroundStyle(TallyStyle.accent) }
        }.frame(width: 15, height: 15)
    }

    private func option(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { HStack(spacing: 7) { indicator(selected); Text(title).font(.system(size: 12)) } }
            .buttonStyle(.plain).accessibilityValue(selected ? store.text("開啟", "On") : store.text("關閉", "Off"))
    }

    private func periodName(_ period: UsagePeriod) -> String {
        switch period { case .daily: store.text("今日", "Today"); case .weekly: store.text("本週", "This week"); case .monthly: store.text("本月", "This month") }
    }
}
