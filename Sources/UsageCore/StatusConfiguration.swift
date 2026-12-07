import Foundation

public enum StatusMetric: String, CaseIterable, Codable, Sendable {
    case tokens, cost, input, cached, output, requests, cacheRate
}

public struct StatusConfiguration: Codable, Equatable, Sendable {
    public var period: UsagePeriod
    public var metrics: [StatusMetric]
    public var showsIcon: Bool
    public var compactNumbers: Bool

    public init(period: UsagePeriod = .daily, metrics: [StatusMetric] = [.tokens], showsIcon: Bool = true, compactNumbers: Bool = true) {
        self.period = period
        self.metrics = Array(metrics.reduce(into: [StatusMetric]()) { if !$0.contains($1) { $0.append($1) } }.prefix(3))
        self.showsIcon = showsIcon || metrics.isEmpty
        self.compactNumbers = compactNumbers
    }

    public func normalized() -> Self {
        .init(period: period, metrics: metrics, showsIcon: showsIcon, compactNumbers: compactNumbers)
    }

    public func title(summary: UsageSummary) -> String {
        metrics.map { metric in
            switch metric {
            case .tokens: number(summary.tokens.total)
            case .cost:
                summary.unpricedModels.isEmpty || summary.hasPricedUsage
                    ? "≈" + summary.costUSD.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US"))) + (summary.unpricedModels.isEmpty ? "" : "*")
                    : "≈—"
            case .input: "↓" + number(summary.tokens.input)
            case .cached: "C " + number(summary.tokens.cached)
            case .output: "↑" + number(summary.tokens.output)
            case .requests: "R " + number(Int64(summary.requests))
            case .cacheRate: summary.tokens.cacheRatio.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "—"
            }
        }.joined(separator: " · ")
    }

    private func number(_ value: Int64) -> String {
        guard compactNumbers else { return value.formatted(.number.grouping(.automatic)) }
        let magnitude = Double(value)
        let scale: (Double, String) = magnitude >= 1e9 ? (1e9, "B") : magnitude >= 1e6 ? (1e6, "M") : magnitude >= 1e3 ? (1e3, "K") : (1, "")
        let decimals = scale.0 >= 1e9 ? 4 : scale.0 >= 1e6 ? 3 : 2
        return (magnitude / scale.0).formatted(.number.precision(.fractionLength(0...decimals))) + scale.1
    }
}
