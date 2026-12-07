import Foundation

public struct IndexStatus: Sendable {
    public var revision: UInt64
    public var fileCount: Int
    public var sourceFound: Bool
    public var warnings: [String]
    public var checkedAt: Date
    public var lastActivity: Date?
    public var watchPaths: [String]
}

public struct DashboardSnapshot: Sendable {
    public var revision: UInt64
    public var report: UsageReport
    public var statusSummary: UsageSummary
}

public actor UsageEngine {
    private let index: LogIndex
    private let pricing: PricingCatalog
    private var events: [UsageEvent] = []
    private var revision: UInt64 = 0
    private var reports: [String: UsageReport] = [:]
    public private(set) var reportBuildCount = 0

    public init(cacheURL: URL? = nil, pricing: PricingCatalog = .bundled) {
        index = LogIndex(cacheURL: cacheURL)
        self.pricing = pricing
    }

    public func refresh(paths: [String], rebuild: Bool = false, changedFiles: Set<String>? = nil) async -> IndexStatus {
        let result = await index.scan(paths: paths, force: rebuild, changedFiles: changedFiles)
        if result.revision != revision {
            events = result.events
            revision = result.revision
            reports.removeAll(keepingCapacity: true)
        }
        return .init(revision: revision, fileCount: result.fileCount, sourceFound: result.sourceFound,
                     warnings: result.warnings, checkedAt: result.updatedAt, lastActivity: events.last?.date, watchPaths: result.watchPaths)
    }

    public func snapshot(period: UsagePeriod, anchor: Date, statusPeriod: UsagePeriod, now: Date = Date()) -> DashboardSnapshot {
        .init(revision: revision, report: report(period: period, anchor: anchor),
              statusSummary: report(period: statusPeriod, anchor: now).summary)
    }

    private func report(period: UsagePeriod, anchor: Date) -> UsageReport {
        let calendar = Calendar.current
        let interval = period.interval(containing: anchor, calendar: calendar)
        let key = "\(period.rawValue):\(interval.start.timeIntervalSince1970):\(calendar.timeZone.identifier)"
        if let report = reports[key] { return report }
        let report = UsageReport.make(events: events, period: period, anchor: anchor, pricing: pricing, calendar: calendar)
        if reports.count >= 12 { reports.removeAll(keepingCapacity: true) }
        reports[key] = report
        reportBuildCount += 1
        return report
    }
}
