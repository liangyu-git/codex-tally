import Foundation
import UsageCore

/// Headless diagnostics use the same index and report engine as the menu bar UI.
enum ReportCommand {
    static func run() -> Never {
        let arguments = ProcessInfo.processInfo.arguments
        func option(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
            return arguments[index + 1]
        }
        let paths = option("--source")?.split(separator: ",").map(String.init) ?? LogIndex.defaultSources
        let period = UsagePeriod(rawValue: option("--period") ?? "daily") ?? .daily
        Task.detached(priority: .utility) {
            let cache = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("CodexTally/usage-index-v1.json")
            let index = LogIndex(cacheURL: arguments.contains("--no-cache") ? nil : cache)
            let started = Date()
            let scan = await index.scan(paths: paths)
            let report = UsageReport.make(events: scan.events, period: period, anchor: Date(), pricing: .bundled)
            let elapsed = Date().timeIntervalSince(started)
            let followUp = await index.scan(paths: paths)
            let output = HeadlessReport(period: period.rawValue, sourceFound: scan.sourceFound, fileCount: scan.fileCount,
                retainedRequests: scan.events.count, requests: report.summary.requests,
                sessions: report.summary.sessions.count, inputTokens: report.summary.tokens.input,
                cachedInputTokens: report.summary.tokens.cached, outputTokens: report.summary.tokens.output,
                totalTokens: report.summary.tokens.total, estimatedCostUSD: report.summary.costUSD,
                unpricedModels: report.summary.unpricedModels.sorted(), warnings: scan.warnings,
                initialScanSeconds: elapsed, initialScannedBytes: scan.scannedBytes,
                followUpScannedBytes: followUp.scannedBytes)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            do {
                var data = try encoder.encode(output)
                data.append(10)
                try FileHandle.standardOutput.write(contentsOf: data)
                exit(scan.sourceFound ? 0 : 1)
            } catch {
                try? FileHandle.standardError.write(contentsOf: Data("Could not encode usage report.\n".utf8))
                exit(1)
            }
        }
        dispatchMain()
    }
}

private struct HeadlessReport: Encodable {
    let period: String
    let sourceFound: Bool
    let fileCount: Int
    let retainedRequests: Int
    let requests: Int
    let sessions: Int
    let inputTokens: Int64
    let cachedInputTokens: Int64
    let outputTokens: Int64
    let totalTokens: Int64
    let estimatedCostUSD: Double
    let unpricedModels: [String]
    let warnings: [String]
    let initialScanSeconds: Double
    let initialScannedBytes: UInt64
    let followUpScannedBytes: UInt64
}
