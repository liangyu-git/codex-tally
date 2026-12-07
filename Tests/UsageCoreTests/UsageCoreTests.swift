import Foundation
import Testing
@testable import UsageCore

private func line(_ type: String, _ payload: [String: Any], date: String = "2026-12-07T02:00:00.000Z") -> Data {
    var data = try! JSONSerialization.data(withJSONObject: ["timestamp": date, "type": type, "payload": payload], options: .sortedKeys)
    data.append(10)
    return data
}

private func usage(_ input: Int, _ cached: Int = 0, _ output: Int = 0, reasoning: Int = 0) -> [String: Int] {
    ["input_tokens": input, "cached_input_tokens": cached, "output_tokens": output, "reasoning_output_tokens": reasoning, "total_tokens": input + output]
}

private func tokenCount(_ total: [String: Int], last: [String: Int]? = nil, date: String = "2026-12-07T02:00:01.000Z") -> Data {
    line("event_msg", ["type": "token_count", "info": ["total_token_usage": total, "last_token_usage": last ?? total]], date: date)
}

private func tempDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("CodexTallyTests-\(UUID())")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test func richRecordAndLegacyUIEventAreCountedOnce() {
    let parser = RolloutParser()
    var cursor = RolloutCursor(sessionID: "child")
    parser.parse(line("session_meta", ["id": "child"]), cursor: &cursor)
    parser.parse(line("token_usage_record", ["thread_id": "child", "response_id": "req-1", "model": "gpt-5", "usage": usage(100, 60, 20), "thread_token_usage": usage(100, 60, 20)]), cursor: &cursor)
    parser.parse(tokenCount(usage(100, 60, 20)), cursor: &cursor)
    parser.parse(tokenCount(usage(100, 60, 20), date: "2026-12-07T02:00:10.000Z"), cursor: &cursor)
    #expect(cursor.events.count == 1)
    #expect(cursor.events.values.first?.tokens.total == 120)
}

@Test func cumulativeLegacyEventsUseDeltasAndRecoverFromReset() {
    let parser = RolloutParser()
    var cursor = RolloutCursor(sessionID: "one")
    parser.parse(tokenCount(usage(100, 20, 10)), cursor: &cursor)
    parser.parse(tokenCount(usage(250, 100, 30), last: usage(150, 80, 20), date: "2026-12-07T02:00:03.000Z"), cursor: &cursor)
    // Compaction/restart resets the cumulative counter; only the new request is included.
    parser.parse(tokenCount(usage(40, 10, 5), date: "2026-12-07T02:00:05.000Z"), cursor: &cursor)
    let total = cursor.events.values.reduce(TokenUsage()) { $0 + $1.tokens }
    #expect(total == TokenUsage(input: 290, cached: 110, output: 35))
}

@Test func copiedForkRecordsDoNotBelongToChild() {
    let parser = RolloutParser()
    var cursor = RolloutCursor(sessionID: "child")
    parser.parse(line("session_meta", ["id": "child", "forked_from_id": "parent"]), cursor: &cursor)
    // Copied session metadata must not overwrite the child's identity.
    parser.parse(line("session_meta", ["id": "parent"], date: "2026-12-06T02:00:00.000Z"), cursor: &cursor)
    parser.parse(line("token_usage_record", ["thread_id": "parent", "response_id": "parent-request", "model": "gpt-5", "usage": usage(100)]), cursor: &cursor)
    parser.parse(tokenCount(usage(100), date: "2026-12-06T02:00:00.000Z"), cursor: &cursor)
    parser.parse(tokenCount(usage(150), last: usage(50), date: "2026-12-07T02:00:03.000Z"), cursor: &cursor)
    #expect(cursor.sessionID == "child")
    #expect(cursor.events.count == 1)
    #expect(cursor.events.values.first?.tokens.total == 50)
}

@Test func recordedModelAndTierFollowEachRequest() {
    let parser = RolloutParser()
    var cursor = RolloutCursor(sessionID: "one")
    parser.parse(line("event_msg", ["type": "thread_settings_applied", "thread_id": "one", "thread_settings": ["model": "gpt-5", "service_tier": "priority"]]), cursor: &cursor)
    parser.parse(tokenCount(usage(100)), cursor: &cursor)
    parser.parse(line("turn_context", ["model": "gpt-5.2", "service_tier": "flex"]), cursor: &cursor)
    parser.parse(tokenCount(usage(200), last: usage(100), date: "2026-12-07T02:00:04.000Z"), cursor: &cursor)
    let events = cursor.events.values.sorted { $0.date < $1.date }
    #expect(events.map(\.model) == ["gpt-5", "gpt-5.2"])
    #expect(events.map(\.tier) == ["priority", "flex"])
}

@Test func incrementalIndexWaitsForCompleteLinesAndSurvivesRestart() async throws {
    let directory = try tempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("rollout.jsonl")
    let cache = directory.appendingPathComponent("index.json")
    let first = line("session_meta", ["id": "one"]) + tokenCount(usage(100))
    try first.write(to: file)
    let index = LogIndex(cacheURL: cache)
    let a = await index.scan(paths: [directory.path])
    #expect(a.events.count == 1)
    #expect(a.scannedBytes == UInt64(first.count))
    let noChange = await index.scan(paths: [directory.path])
    #expect(noChange.scannedBytes == 0)
    let next = tokenCount(usage(200), date: "2026-12-07T02:00:04.000Z")
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: next.dropLast(5))
    let partial = await index.scan(paths: [directory.path])
    #expect(partial.events.count == 1)
    try handle.write(contentsOf: next.suffix(5))
    try handle.close()
    let restored = LogIndex(cacheURL: cache)
    let b = await restored.scan(paths: [directory.path])
    #expect(b.events.count == 2)
    #expect(b.events.reduce(Int64(0)) { $0 + $1.tokens.total } == 200)
    #expect(b.scannedBytes == UInt64(next.count))
    // Log replacement must drop the old version rather than accumulating it.
    try (line("session_meta", ["id": "two"]) + tokenCount(usage(30))).write(to: file, options: .atomic)
    let c = await restored.scan(paths: [directory.path])
    #expect(c.events.count == 1)
    #expect(c.events.first?.tokens.total == 30)
}

@Test func activeArchiveAndMultipleHomesDeduplicate() async throws {
    let root = try tempDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    for child in ["sessions", "archived_sessions", "other"] {
        try FileManager.default.createDirectory(at: root.appendingPathComponent(child), withIntermediateDirectories: true)
    }
    let rich = line("session_meta", ["id": "one"]) + line("token_usage_record", ["thread_id": "one", "response_id": "shared-response", "model": "gpt-5", "usage": usage(100)])
    try rich.write(to: root.appendingPathComponent("sessions/rollout.jsonl"))
    try (line("session_meta", ["id": "one"]) + tokenCount(usage(900))).write(to: root.appendingPathComponent("archived_sessions/rollout.jsonl"))
    try rich.write(to: root.appendingPathComponent("other/rollout.jsonl"))
    let result = await LogIndex().scan(paths: [root.path, root.appendingPathComponent("other").path])
    #expect(result.events.count == 1)
    #expect(result.events.first?.tokens.total == 100)
    #expect(result.fileCount == 2)
}

@Test func appendDuringReadDoesNotCauseFullRescanAtNextCheck() async throws {
    let directory = try tempDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("rollout.jsonl")
    let cache = directory.appendingPathComponent("index.json")
    try (line("session_meta", ["id": "one"]) + tokenCount(usage(100))).write(to: file)
    _ = await LogIndex(cacheURL: cache).scan(paths: [directory.path])
    // Reproduce a real filesystem race: the reader reached a later EOF than the stat taken
    // before it started, so the saved observed length/mtime precede the committed offset.
    var saved = try JSONSerialization.jsonObject(with: Data(contentsOf: cache)) as! [String: Any]
    var cursors = saved["cursors"] as! [String: [String: Any]]
    let key = try #require(cursors.keys.first)
    cursors[key]!["observedSize"] = 1
    cursors[key]!["modifiedAt"] = 1.0
    saved["cursors"] = cursors
    try JSONSerialization.data(withJSONObject: saved).write(to: cache)
    let result = await LogIndex(cacheURL: cache).scan(paths: [directory.path])
    #expect(result.scannedBytes == 0)
    #expect(result.events.count == 1)
    #expect(result.events.first?.tokens.total == 100)
}

@Test func pricingDoesNotDoubleBillCacheOrReasoningAndKeepsUnknownModelsUnknown() {
    let catalog = PricingCatalog(updatedAt: "test", source: "test", models: ["known": [
        "input_cost_per_token": 0.000002,
        "cache_read_input_token_cost": 0.0000002,
        "output_cost_per_token": 0.000010,
        "input_cost_per_token_priority": 0.000004,
        "cache_read_input_token_cost_priority": 0.0000004,
        "output_cost_per_token_priority": 0.000020
    ]])
    var event = UsageEvent(id: "x", date: Date(), sessionID: "one", model: "known", tokens: .init(input: 1000, cached: 600, output: 100, reasoning: 80))
    #expect(abs(catalog.cost(for: event)! - 0.00192) < 1e-12)
    event.tier = "priority"
    #expect(abs(catalog.cost(for: event)! - 0.00384) < 1e-12)
    event.model = "unreleased-model"
    #expect(catalog.cost(for: event) == nil)
    var summary = UsageSummary()
    summary.include(event, pricing: catalog)
    #expect(summary.unpricedModels == ["unreleased-model"])
    #expect(!summary.hasPricedUsage)
    #expect(event.tokens.total == 1100)
}

@Test func calendarBucketsRespectDSTAndMondayWeeks() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let formatter = ISO8601DateFormatter()
    let spring = formatter.date(from: "2026-03-08T12:00:00Z")!
    let autumn = formatter.date(from: "2026-11-01T12:00:00Z")!
    #expect(UsagePeriod.daily.buckets(containing: spring, calendar: calendar).count == 23)
    #expect(UsagePeriod.daily.buckets(containing: autumn, calendar: calendar).count == 25)
    let week = UsagePeriod.weekly.interval(containing: autumn, calendar: calendar)
    #expect(calendar.component(.weekday, from: week.start) == 2)
    #expect(UsagePeriod.monthly.buckets(containing: spring, calendar: calendar).count == 31)
}

@Test func reportUsesHalfOpenIntervalsAndMatchesBucketTotals() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let day = ISO8601DateFormatter().date(from: "2026-12-07T00:00:00Z")!
    let events = [0.0, 3600, 86399, 86400].enumerated().map { index, seconds in
        UsageEvent(id: "\(index)", date: day.addingTimeInterval(seconds), sessionID: "one", model: "unknown", tokens: .init(input: 10, cached: 5, output: 2))
    }
    let report = UsageReport.make(events: events, period: .daily, anchor: day, pricing: .bundled, calendar: calendar)
    #expect(report.summary.tokens.total == 36)
    #expect(report.buckets.reduce(Int64(0)) { $0 + $1.summary.tokens.total } == 36)
    #expect(report.summary.unpricedModels == ["unknown"])
}
