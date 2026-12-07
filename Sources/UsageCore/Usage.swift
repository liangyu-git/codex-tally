import Foundation

public struct TokenUsage: Codable, Hashable, Sendable {
    public var input: Int64
    public var cached: Int64
    public var output: Int64
    public var reasoning: Int64
    public var total: Int64 { input + output }
    public var uncached: Int64 { max(0, input - cached) }
    public var cacheRatio: Double? { input > 0 ? Double(cached) / Double(input) : nil }

    public init(input: Int64 = 0, cached: Int64 = 0, output: Int64 = 0, reasoning: Int64 = 0) {
        self.input = max(0, input)
        self.cached = min(max(0, cached), max(0, input))
        self.output = max(0, output)
        self.reasoning = min(max(0, reasoning), max(0, output))
    }

    init(_ dictionary: [String: Any]) {
        func number(_ key: String) -> Int64 { (dictionary[key] as? NSNumber)?.int64Value ?? 0 }
        self.init(input: number("input_tokens"), cached: number("cached_input_tokens"),
                  output: number("output_tokens"), reasoning: number("reasoning_output_tokens"))
    }

    public static func + (lhs: Self, rhs: Self) -> Self {
        .init(input: lhs.input + rhs.input, cached: lhs.cached + rhs.cached,
              output: lhs.output + rhs.output, reasoning: lhs.reasoning + rhs.reasoning)
    }

    func delta(from previous: Self) -> Self {
        .init(input: input - previous.input, cached: cached - previous.cached,
              output: output - previous.output, reasoning: reasoning - previous.reasoning)
    }
}

public struct UsageEvent: Codable, Identifiable, Sendable, Equatable {
    public var id: String
    public var date: Date
    public var sessionID: String
    public var model: String
    public var tier: String
    public var tokens: TokenUsage
    public var isApproximate: Bool

    public init(id: String, date: Date, sessionID: String, model: String, tier: String = "standard",
                tokens: TokenUsage, isApproximate: Bool = false) {
        self.id = id; self.date = date; self.sessionID = sessionID; self.model = model
        self.tier = tier; self.tokens = tokens; self.isApproximate = isApproximate
    }
}

public enum UsagePeriod: String, CaseIterable, Codable, Sendable {
    case daily, weekly, monthly

    public func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        var calendar = calendar
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        let component: Calendar.Component = switch self {
        case .daily: .day
        case .weekly: .weekOfYear
        case .monthly: .month
        }
        return calendar.dateInterval(of: component, for: date)!
    }

    public func shifted(_ date: Date, by amount: Int, calendar: Calendar = .current) -> Date {
        let component: Calendar.Component = switch self {
        case .daily: .day
        case .weekly: .weekOfYear
        case .monthly: .month
        }
        return calendar.date(byAdding: component, value: amount, to: date) ?? date
    }

    public func buckets(containing date: Date, calendar: Calendar = .current) -> [DateInterval] {
        let interval = interval(containing: date, calendar: calendar)
        let component: Calendar.Component = self == .daily ? .hour : .day
        var result: [DateInterval] = []
        var start = interval.start
        while start < interval.end, result.count < 32 {
            guard let end = calendar.date(byAdding: component, value: 1, to: start), end > start else { break }
            result.append(.init(start: start, end: min(end, interval.end)))
            start = end
        }
        return result
    }
}

public struct UsageSummary: Sendable {
    public var tokens = TokenUsage()
    public var costUSD: Double = 0
    public var unpricedModels = Set<String>()
    public var sessions = Set<String>()
    public var requests: Int = 0
    public var approximateRequests: Int = 0
    public var hasPricedUsage: Bool = false

    public init() {}

    public mutating func include(_ event: UsageEvent, pricing: PricingCatalog) {
        include(event, cost: pricing.cost(for: event))
    }

    mutating func include(_ event: UsageEvent, cost: Double?) {
        tokens = tokens + event.tokens
        requests += 1
        sessions.insert(event.sessionID)
        if event.isApproximate { approximateRequests += 1 }
        if let cost {
            costUSD += cost
            hasPricedUsage = true
        } else if event.tokens.total > 0 {
            unpricedModels.insert(event.model)
        }
    }
}

public struct UsageBucket: Identifiable, Sendable {
    public var id: Date { interval.start }
    public var interval: DateInterval
    public var summary: UsageSummary
}

public struct ModelSummary: Identifiable, Sendable {
    public var id: String { model }
    public var model: String
    public var summary: UsageSummary
}

public struct UsageReport: Sendable {
    public var interval: DateInterval
    public var summary: UsageSummary
    public var buckets: [UsageBucket]
    public var models: [ModelSummary]

    public static func make(events: [UsageEvent], period: UsagePeriod, anchor: Date,
                            pricing: PricingCatalog, calendar: Calendar = .current) -> Self {
        let interval = period.interval(containing: anchor, calendar: calendar)
        var summary = UsageSummary()
        var buckets = period.buckets(containing: anchor, calendar: calendar).map {
            UsageBucket(interval: $0, summary: .init())
        }
        var models: [String: UsageSummary] = [:]
        for event in events where event.date >= interval.start && event.date < interval.end {
            let cost = pricing.cost(for: event)
            summary.include(event, cost: cost)
            models[event.model, default: .init()].include(event, cost: cost)
            if let index = buckets.firstIndex(where: { event.date >= $0.interval.start && event.date < $0.interval.end }) {
                buckets[index].summary.include(event, cost: cost)
            }
        }
        return .init(interval: interval, summary: summary, buckets: buckets,
                     models: models.map { .init(model: $0.key, summary: $0.value) }
                        .sorted { $0.summary.tokens.total > $1.summary.tokens.total })
    }
}
