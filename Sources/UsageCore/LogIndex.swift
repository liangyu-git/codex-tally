import Foundation
import Darwin

struct RolloutCursor: Codable, Sendable {
    var offset: UInt64 = 0
    var fileNumber: UInt64 = 0
    var modifiedAt: Double = 0
    var observedSize: UInt64?
    var model = "unknown"
    var tier = "standard"
    var sessionID: String
    var firstMetadataSeen = false
    var isFork = false
    var ownStartedAt: Date?
    var lastTotal = TokenUsage()
    var lastRichUsage: TokenUsage?
    var lastRichDate: Date?
    var events: [String: UsageEvent] = [:]
    var malformedLines = 0
    var usageRevision: UInt64?

    init(sessionID: String) { self.sessionID = sessionID }
}

/// The parser retains usage metadata only. Prompt, response, tool and authentication content is discarded.
struct RolloutParser {
    static func isRelevant(_ bytes: UnsafePointer<CChar>, count: Int) -> Bool {
        // ASCII type tags do not need Unicode-normalized String searches for every log line.
        ["session_meta", "turn_context", "token_usage_record", "token_count", "thread_settings_applied"].contains { tag in
            tag.withCString { strnstr(bytes, $0, count) != nil }
        }
    }
    private let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private let whole = ISO8601DateFormatter()

    func parse(_ data: Data, cursor: inout RolloutCursor) {
        // The streaming reader filters header tags before decoding potentially large JSON rows.
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = object["type"] as? String, let payload = object["payload"] as? [String: Any] else {
            cursor.malformedLines += 1
            return
        }
        let dateString = object["timestamp"] as? String ?? ""
        let date = fractional.date(from: dateString) ?? whole.date(from: dateString)
        switch type {
        case "session_meta":
            // A fork can contain more than one session_meta. Only its own first header establishes identity.
            if !cursor.firstMetadataSeen {
                if let id = payload["id"] as? String { cursor.sessionID = id }
                cursor.isFork = payload["forked_from_id"] as? String != nil || payload["parent_thread_id"] as? String != nil
                cursor.ownStartedAt = date
                cursor.firstMetadataSeen = true
            }
        case "turn_context":
            if let model = payload["model"] as? String { cursor.model = model }
            if let tier = payload["service_tier"] as? String { cursor.tier = tier }
        case "token_usage_record":
            guard let date, let usage = payload["usage"] as? [String: Any] else { return }
            // New rollouts explicitly identify copied parent requests. They never belong to the child.
            if let thread = payload["thread_id"] as? String, thread != cursor.sessionID { return }
            let tokens = TokenUsage(usage)
            guard tokens.total > 0 else { return }
            let responseID = payload["response_id"] as? String
            let id = responseID.map { "response:\($0)" } ?? "record:\(cursor.sessionID):\(dateString):\(tokens.total)"
            let model = payload["model"] as? String ?? cursor.model
            let tier = payload["service_tier"] as? String ?? cursor.tier
            insert(.init(id: id, date: date, sessionID: cursor.sessionID, model: model,
                         tier: tier, tokens: tokens, isApproximate: model == "unknown"), into: &cursor)
            if let total = payload["thread_token_usage"] as? [String: Any] { cursor.lastTotal = TokenUsage(total) }
            cursor.lastRichUsage = tokens
            cursor.lastRichDate = date
        case "event_msg":
            switch payload["type"] as? String {
            case "thread_settings_applied":
                if let thread = payload["thread_id"] as? String, thread != cursor.sessionID { return }
                if let settings = payload["thread_settings"] as? [String: Any] {
                    if let model = settings["model"] as? String { cursor.model = model }
                    if let tier = settings["service_tier"] as? String { cursor.tier = tier }
                }
            case "token_count":
                guard let date, let info = payload["info"] as? [String: Any],
                      let rawTotal = info["total_token_usage"] as? [String: Any] else { return }
                let total = TokenUsage(rawTotal)
                let previous = cursor.lastTotal
                cursor.lastTotal = total
                let last = (info["last_token_usage"] as? [String: Any]).map(TokenUsage.init)
                // The rich record and the following UI token_count describe the same request.
                if let richDate = cursor.lastRichDate, let rich = cursor.lastRichUsage,
                   abs(date.timeIntervalSince(richDate)) < 2, last == rich { return }
                guard total != previous else { return }
                if cursor.isFork, let start = cursor.ownStartedAt, date < start { return }
                let reset = total.input < previous.input || total.output < previous.output
                let tokens = reset ? (last ?? total) : total.delta(from: previous)
                guard tokens.total > 0 else { return }
                let id = "legacy:\(cursor.sessionID):\(dateString):\(total.input):\(total.output)"
                insert(.init(id: id, date: date, sessionID: cursor.sessionID, model: cursor.model,
                             tier: cursor.tier, tokens: tokens, isApproximate: cursor.model == "unknown"), into: &cursor)
            default: break
            }
        default: break
        }
    }
    private func insert(_ event: UsageEvent, into cursor: inout RolloutCursor) {
        guard cursor.events[event.id] != event else { return }
        cursor.events[event.id] = event
        cursor.usageRevision = (cursor.usageRevision ?? 0) &+ 1
    }
}

public struct ScanResult: Sendable {
    public var events: [UsageEvent]
    public var fileCount: Int
    public var sourceFound: Bool
    public var warnings: [String]
    public var scannedBytes: UInt64
    public var updatedAt: Date
    public var revision: UInt64
    public var inspectedFileCount: Int
    public var watchPaths: [String]
}

private struct SavedIndex: Codable {
    var version = 1
    var sources: [String]
    var cursors: [String: RolloutCursor]
}

public actor LogIndex {
    private var cursors: [String: RolloutCursor] = [:]
    private var sources: [String] = []
    private var loaded = false
    private var mergedEvents: [UsageEvent] = []
    private var mergedIDs = Set<String>()
    private var lastSaved = Date.distantPast
    private var revision: UInt64 = 0
    private var hasMerged = false
    private var knownFiles: [String: URL] = [:]
    private var fileKeysByPath: [String: String] = [:]
    private var knownSourceFound = false
    private var discoveryWarnings = Set<String>()
    private var failedFiles = Set<String>()
    private let cacheURL: URL?

    public init(cacheURL: URL? = nil) { self.cacheURL = cacheURL }

    public static var defaultSources: [String] {
        let configured = ProcessInfo.processInfo.environment["CODEX_HOME"]
        return (configured ?? "~/.codex").split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
    }

    public func scan(paths: [String], force: Bool = false, changedFiles: Set<String>? = nil) -> ScanResult {
        var seen = Set<String>()
        let paths = paths.filter { !$0.isEmpty }.map(SourcePath.canonical).filter { seen.insert($0).inserted }
        let changedFiles = changedFiles.map { Set($0.map(SourcePath.canonical)) }
        if !loaded {
            if let cacheURL, let data = try? Data(contentsOf: cacheURL, options: .mappedIfSafe),
               let saved = try? JSONDecoder().decode(SavedIndex.self, from: data),
               saved.version == 1, saved.sources == paths { cursors = saved.cursors }
            sources = paths
            loaded = true
        }
        if sources != paths || force {
            cursors = [:]
            mergedEvents = []
            mergedIDs = []
            hasMerged = false
            knownFiles = [:]
            fileKeysByPath = [:]
            failedFiles = []
            sources = paths
        }
        let manager = FileManager.default
        var discovered: [String: URL] = [:]
        let targeted = !force && !knownFiles.isEmpty && (changedFiles.map { $0.allSatisfy { fileKeysByPath[$0] != nil } } ?? false)
        var warnings = targeted ? discoveryWarnings : []
        var sourceFound = targeted ? knownSourceFound : false
        var compressedCount = 0
        if targeted, let changedFiles {
            for path in changedFiles {
                if let key = fileKeysByPath[path], let url = knownFiles[key] { discovered[key] = url }
            }
        } else {
          for (rootIndex, path) in paths.enumerated() {
            let root = URL(fileURLWithPath: path)
            var isDirectory: ObjCBool = false
            guard manager.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            sourceFound = true
            let children = ["sessions", "archived_sessions"].map { root.appendingPathComponent($0) }
            let existing = children.filter { manager.fileExists(atPath: $0.path) }
            // Active copies take precedence over archived copies of the same relative rollout.
            for directory in existing.isEmpty ? [root] : existing {
                guard let enumerator = manager.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey],
                                                          options: [.skipsHiddenFiles], errorHandler: { _, _ in
                    warnings.insert("readError"); return true
                }) else { warnings.insert("readError"); continue }
                for case let url as URL in enumerator {
                    if url.lastPathComponent.hasSuffix(".jsonl.zst") { compressedCount += 1; continue }
                    guard url.pathExtension == "jsonl", (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                    let relative = String(url.path.dropFirst(directory.path.count))
                    let key = "\(rootIndex):\(relative)"
                    if discovered[key] == nil { discovered[key] = url }
                }
            }
          }
          if compressedCount > 0 { warnings.insert("compressedLogs") }
          knownFiles = discovered
          fileKeysByPath = Dictionary(discovered.map { ($0.value.path, $0.key) }, uniquingKeysWith: { first, _ in first })
          knownSourceFound = sourceFound
          discoveryWarnings = warnings
        }
        var updatedCursors: [String: RolloutCursor] = targeted ? cursors : [:]
        var scannedBytes: UInt64 = 0
        var changed = false
        var usageChanged = false
        var canAppend = hasMerged
        var appendedEvents: [UsageEvent] = []
        var appendedIDs = Set<String>()
        let parser = RolloutParser()
        for (key, url) in discovered {
            do {
                let attributes = try manager.attributesOfItem(atPath: url.path)
                let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
                let number = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
                let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                var cursor = cursors[key] ?? RolloutCursor(sessionID: url.deletingPathExtension().lastPathComponent)
                if size < cursor.offset || (cursor.fileNumber != 0 && number != cursor.fileNumber)
                    || (size == cursor.offset && size == cursor.observedSize && cursor.modifiedAt != 0 && modified != cursor.modifiedAt) {
                    cursor = RolloutCursor(sessionID: url.deletingPathExtension().lastPathComponent)
                    canAppend = false
                    changed = true
                }
                if size > cursor.offset {
                    let start = cursor.offset
                    try read(url: url, cursor: &cursor, parser: parser)
                    scannedBytes += cursor.offset - start
                    changed = true
                }
                cursor.fileNumber = number
                cursor.modifiedAt = modified
                cursor.observedSize = size
                if cursor.usageRevision != cursors[key]?.usageRevision || cursor.events.count != cursors[key]?.events.count {
                    usageChanged = true
                    if canAppend {
                        for (id, event) in cursor.events where cursors[key]?.events[id] != event {
                            guard cursors[key]?.events[id] == nil, !mergedIDs.contains(id), appendedIDs.insert(id).inserted else {
                                canAppend = false; break
                            }
                            appendedEvents.append(event)
                        }
                    }
                }
                if cursor.malformedLines > 0 { warnings.insert("malformedLogs") }
                updatedCursors[key] = cursor
                failedFiles.remove(key)
            } catch {
                let code = (error as NSError).code
                if code == NSFileReadNoSuchFileError || code == NSFileNoSuchFileError {
                    updatedCursors.removeValue(forKey: key)
                    knownFiles.removeValue(forKey: key)
                    fileKeysByPath.removeValue(forKey: url.path)
                    changed = true; usageChanged = true; canAppend = false
                    continue
                }
                failedFiles.insert(key)
                // A transient failure keeps the last successful metrics for this file.
                if let previous = cursors[key] { updatedCursors[key] = previous }
            }
        }
        failedFiles.formIntersection(knownFiles.keys)
        if !failedFiles.isEmpty { warnings.insert("readError") }
        if updatedCursors.values.contains(where: { $0.malformedLines > 0 }) { warnings.insert("malformedLogs") }
        if Set(updatedCursors.keys) != Set(cursors.keys) { changed = true; usageChanged = true; canAppend = false }
        cursors = updatedCursors
        // Deduplicate response IDs across copied rollouts and multiple Codex homes.
        if usageChanged || !hasMerged {
          if canAppend, !appendedEvents.isEmpty, appendedEvents.allSatisfy({ $0.date >= (mergedEvents.last?.date ?? .distantPast) }) {
            // A live rollout normally adds chronological, unique requests. Avoid sorting
            // the complete retained history for every response; corrections use the full path.
            mergedEvents.append(contentsOf: appendedEvents.sorted { $0.date < $1.date })
            mergedIDs.formUnion(appendedIDs)
          } else {
            var merged: [String: UsageEvent] = [:]
            for key in cursors.keys.sorted() {
                for (id, event) in cursors[key]!.events {
                    if let previous = merged[id], previous.date > event.date { continue }
                    merged[id] = event
                }
            }
            mergedEvents = merged.values.sorted { $0.date < $1.date }
            mergedIDs = Set(merged.keys)
          }
            hasMerged = true
            revision &+= 1
        }
        if changed, let cacheURL, Date().timeIntervalSince(lastSaved) > 60 {
            do {
                try manager.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true,
                                             attributes: [.posixPermissions: 0o700])
                let data = try JSONEncoder().encode(SavedIndex(sources: sources, cursors: cursors))
                try data.write(to: cacheURL, options: .atomic)
                try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cacheURL.path)
                lastSaved = Date()
            } catch { warnings.insert("cacheError") }
        }
        return .init(events: mergedEvents, fileCount: knownFiles.count,
                     sourceFound: sourceFound, warnings: warnings.sorted(), scannedBytes: scannedBytes, updatedAt: Date(), revision: revision, inspectedFileCount: discovered.count,
                     watchPaths: cursors.keys.sorted {
                         let left = cursors[$0]?.modifiedAt ?? 0, right = cursors[$1]?.modifiedAt ?? 0
                         return left == right ? $0 < $1 : left > right
                     }.prefix(32).compactMap { knownFiles[$0]?.path })
    }

    private func read(url: URL, cursor: inout RolloutCursor, parser: RolloutParser) throws {
        // libc's buffered line reader scans large tool-result lines without Swift per-byte iteration
        // or allocating a Data copy for every irrelevant prompt/response row.
        guard let file = fopen(url.path, "r") else { throw CocoaError(.fileReadNoPermission) }
        var buffer: UnsafeMutablePointer<CChar>?
        var capacity = 0
        defer { free(buffer); fclose(file) }
        guard fseeko(file, off_t(cursor.offset), SEEK_SET) == 0 else { throw CocoaError(.fileReadUnknown) }
        while true {
            let count = getline(&buffer, &capacity, file)
            guard count > 0, let buffer else { break }
            guard buffer[count - 1] == 10 else { break }
            autoreleasepool {
                if RolloutParser.isRelevant(UnsafePointer(buffer), count: min(768, count)) {
                    parser.parse(Data(bytes: buffer, count: count - 1), cursor: &cursor)
                }
            }
            cursor.offset += UInt64(count)
        }
        if ferror(file) != 0 { throw CocoaError(.fileReadUnknown) }
        // A partially written trailing line is reread next time; offsets only commit complete lines.
    }
}
