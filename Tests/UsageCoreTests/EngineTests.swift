import Foundation
import Testing
@testable import UsageCore

@Test func idleAndConversationOnlyChangesDoNotRebuildReports() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TallyEngine-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("usage.jsonl")
    let date = ISO8601DateFormatter().string(from: Date())
    let rows: [[String: Any]] = [
        ["timestamp": date, "type": "session_meta", "payload": ["id": "one"]],
        ["timestamp": date, "type": "token_usage_record", "payload": ["thread_id": "one", "response_id": "request-1", "model": "gpt-5", "usage": ["input_tokens": 100, "output_tokens": 20]]]
    ]
    var data = Data()
    for row in rows { data.append(try JSONSerialization.data(withJSONObject: row)); data.append(10) }
    try data.write(to: file)
    let engine = UsageEngine()
    let first = await engine.refresh(paths: [directory.path])
    let a = await engine.snapshot(period: .daily, anchor: Date(), statusPeriod: .daily)
    #expect(a.report.summary.tokens.total == 120)
    let builds = await engine.reportBuildCount
    let idle = await engine.refresh(paths: [directory.path])
    _ = await engine.snapshot(period: .daily, anchor: Date(), statusPeriod: .daily)
    #expect(idle.revision == first.revision)
    #expect(await engine.reportBuildCount == builds)
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("{\"type\":\"response_item\",\"payload\":{\"text\":\"synthetic conversation\"}}\n".utf8))
    try handle.close()
    let conversation = await engine.refresh(paths: [directory.path])
    _ = await engine.snapshot(period: .daily, anchor: Date(), statusPeriod: .daily)
    #expect(conversation.revision == first.revision)
    #expect(await engine.reportBuildCount == builds)
}

@Test func emptySourceRevisionStaysStable() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TallyEmpty-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let index = LogIndex()
    let first = await index.scan(paths: [directory.path])
    let next = await index.scan(paths: [directory.path])
    #expect(first.revision == next.revision)
}

@Test func targetedRefreshReadsOnlyChangedLogAndDiscoversNewFiles() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TallyTarget-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let date = ISO8601DateFormatter().string(from: Date())
    func row(_ id: String, _ amount: Int) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["timestamp": date, "type": "token_usage_record", "payload": ["response_id": id, "model": "gpt-5", "usage": ["input_tokens": amount]]]) + Data([10])
    }
    let a = directory.appendingPathComponent("one.jsonl")
    let b = directory.appendingPathComponent("two.jsonl")
    try row("a", 10).write(to: a)
    try row("b", 20).write(to: b)
    let index = LogIndex()
    _ = await index.scan(paths: [directory.path])
    let extra = try row("c", 30)
    let handle = try FileHandle(forWritingTo: a)
    try handle.seekToEnd(); try handle.write(contentsOf: extra); try handle.close()
    let updated = await index.scan(paths: [directory.path], changedFiles: [a.path])
    #expect(updated.fileCount == 2)
    #expect(updated.inspectedFileCount == 1)
    #expect(updated.scannedBytes == UInt64(extra.count))
    #expect(updated.events.reduce(Int64(0)) { $0 + $1.tokens.total } == 60)
    let c = directory.appendingPathComponent("three.jsonl")
    try row("d", 40).write(to: c)
    let discovered = await index.scan(paths: [directory.path], changedFiles: [c.path])
    #expect(discovered.fileCount == 3)
    #expect(discovered.events.count == 4)
    try FileManager.default.removeItem(at: b)
    let removed = await index.scan(paths: [directory.path], changedFiles: [b.path])
    #expect(removed.fileCount == 2)
    #expect(removed.events.reduce(Int64(0)) { $0 + $1.tokens.total } == 80)
}

@Test func replacingOneLogWithAnotherDoesNotRetainRemovedUsage() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TallyReplace-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let first = directory.appendingPathComponent("one.jsonl")
    let second = directory.appendingPathComponent("two.jsonl")
    let date = ISO8601DateFormatter().string(from: Date())
    func row(_ id: String, _ input: Int) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: ["timestamp": date, "type": "token_usage_record", "payload": ["response_id": id, "model": "gpt-5", "usage": ["input_tokens": input]]])
        data.append(10); return data
    }
    try row("one", 100).write(to: first)
    let index = LogIndex()
    _ = await index.scan(paths: [directory.path])
    try FileManager.default.removeItem(at: first)
    try row("two", 30).write(to: second)
    let result = await index.scan(paths: [directory.path])
    #expect(result.events.count == 1)
    #expect(result.events.first?.tokens.total == 30)
}

@Test func liveAppendMatchesFreshIndexAfterLateDuplicatesAndCorrections() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TallyLiveMerge-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("usage.jsonl")
    let duplicate = directory.appendingPathComponent("copy.jsonl")
    try Data().write(to: file)
    let index = LogIndex()
    _ = await index.scan(paths: [directory.path])
    let base = Date().addingTimeInterval(-60)
    func row(_ id: String, seconds: Double, input: Int) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["timestamp": ISO8601DateFormatter().string(from: base.addingTimeInterval(seconds)),
            "type": "token_usage_record", "payload": ["response_id": id, "model": "gpt-5", "usage": ["input_tokens": input]]]) + Data([10])
    }
    func compare() async throws {
        let incremental = await index.scan(paths: [directory.path])
        let fresh = await LogIndex().scan(paths: [directory.path])
        #expect(Dictionary(uniqueKeysWithValues: incremental.events.map { ($0.id, $0) }) == Dictionary(uniqueKeysWithValues: fresh.events.map { ($0.id, $0) }))
        #expect(incremental.events.map(\.date) == incremental.events.map(\.date).sorted())
    }
    let writer = try FileHandle(forWritingTo: file)
    defer { try? writer.close() }
    for i in 0..<3 {
        try writer.write(contentsOf: row("request-\(i)", seconds: Double(i), input: 100 + i))
        try await compare()
    }
    try row("request-1", seconds: 1, input: 101).write(to: duplicate)
    try await compare()
    try writer.write(contentsOf: row("late-arrival", seconds: -10, input: 500))
    try await compare()
    try writer.write(contentsOf: row("request-2", seconds: 10, input: 900))
    try await compare()
    try FileManager.default.removeItem(at: duplicate)
    try await compare()
}
