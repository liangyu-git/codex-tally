import AppKit
import Darwin
import SwiftUI
import UsageCore

@MainActor
enum RuntimeCommand {
    static func run(benchmark: Bool) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                let result = try await (benchmark ? measure() : verify())
                let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
                FileHandle.standardOutput.write(data + Data([10]))
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("Runtime check failed: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
        app.run()
        exit(1)
    }

    private static func verify() async throws -> [String: Any] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TallyRuntime-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("runtime.jsonl")
        try Data().write(to: file)
        let suite = "CodexTally.Runtime.\(UUID())"
        guard let defaults = UserDefaults(suiteName: suite) else { throw CheckError.failed("Could not isolate preferences") }
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([folder.path], forKey: "sourcePaths")
        var testNow = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
        let liveStore = UsageStore(cacheURL: folder.appendingPathComponent("index.json"), defaults: defaults, now: { testNow })
        let button = NSButton()
        let presenter = StatusItemPresenter(store: liveStore, button: button)
        defer { withExtendedLifetime(presenter) {}; liveStore.stop() }
        liveStore.start()
        try await waitUntil("Initial background scan did not finish") { !liveStore.isLoading }
        // Keep the writer open, like an active Codex rollout. Never open a panel or manually refresh.
        let writer = try FileHandle(forWritingTo: file)
        defer { try? writer.close() }
        func row(_ id: String, tokens: Int = 1300) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["timestamp": ISO8601DateFormatter().string(from: testNow), "type": "token_usage_record",
                "payload": ["response_id": id, "model": "gpt-5", "usage": ["input_tokens": tokens - 100, "output_tokens": 100]]]) + Data([10])
        }
        var maximumLatency = 0.0
        for (index, expected) in [1300, 2600, 3900].enumerated() {
            let writtenAt = Date()
            try writer.write(contentsOf: row("runtime-\(index)"))
            try await waitUntil("Background status chain stopped at append \(index + 1); total=\(liveStore.statusSummary.tokens.total), title=\(button.title)") {
                liveStore.statusSummary.tokens.total == Int64(expected) &&
                button.title.contains(liveStore.statusConfiguration.title(summary: liveStore.statusSummary)) &&
                button.toolTip?.contains(DisplayFormat.full(Int64(expected))) == true
            }
            maximumLatency = max(maximumLatency, Date().timeIntervalSince(writtenAt))
        }
        // A newly created log must be discovered and then watched while still open.
        let nested = folder.appendingPathComponent("sessions/new-day")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let newFile = nested.appendingPathComponent("new.jsonl")
        let descriptor = open(newFile.path, O_WRONLY | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw CheckError.failed("Could not create held-open rollout") }
        let newWriter = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? newWriter.close() }
        // Root interpretation follows real Codex homes, so keep the original fixture in sessions too.
        try FileManager.default.moveItem(at: file, to: folder.appendingPathComponent("sessions/runtime.jsonl"))
        try newWriter.write(contentsOf: row("new-file"))
        try await waitUntil("A new nested rollout was not discovered while open") { liveStore.statusSummary.tokens.total == 5200 }
        try newWriter.write(contentsOf: row("new-file-append"))
        try await waitUntil("A newly discovered open rollout did not stay live") { liveStore.statusSummary.tokens.total == 6500 }

        liveStore.statusConfiguration = .init(period: .weekly, metrics: [.tokens, .cost, .requests], showsIcon: false, compactNumbers: false)
        liveStore.language = .english
        try await waitUntil("Menu bar customization did not apply") { button.title.contains("R 5") && button.image == nil && button.toolTip?.contains("This week") == true }
        // Rapid navigation cannot depend on the previous asynchronous report's interval.
        liveStore.move(-1)
        liveStore.move(1)
        liveStore.move(1)
        guard liveStore.isCurrentPeriod, liveStore.anchor <= testNow else { throw CheckError.failed("Rapid date navigation entered a future period") }
        liveStore.move(-1)
        try await waitUntil("Historical chart did not load independently") { liveStore.report.summary.tokens.total == 0 && liveStore.statusSummary.tokens.total == 6500 }
        liveStore.goToToday()
        try await waitUntil("Return to today failed") { liveStore.report.summary.tokens.total == 6500 }

        // Day rollover updates both the panel and the menu bar without a click.
        liveStore.statusConfiguration.period = .daily
        testNow = Calendar.current.date(byAdding: .day, value: 1, to: testNow)!
        NotificationCenter.default.post(name: .NSCalendarDayChanged, object: nil)
        try await waitUntil("Day rollover retained yesterday's values") { liveStore.statusSummary.tokens.total == 0 && liveStore.report.summary.tokens.total == 0 && liveStore.isCurrentPeriod }

        let replacement = folder.appendingPathComponent("replacement")
        try FileManager.default.createDirectory(at: replacement, withIntermediateDirectories: true)
        let replacementFile = replacement.appendingPathComponent("usage.jsonl")
        try row("replacement", tokens: 700).write(to: replacementFile)
        liveStore.applySources([replacement.path])
        try await waitUntil("Source switching retained previous metrics") { !liveStore.isLoading && liveStore.statusSummary.tokens.total == 700 }
        let savedConfiguration = liveStore.statusConfiguration
        liveStore.stop()
        let restored = UsageStore(cacheURL: replacement.appendingPathComponent("restored-index.json"), defaults: defaults, now: { testNow })
        defer { restored.stop() }
        guard restored.statusConfiguration == savedConfiguration, restored.sourcePaths == [replacement.path], restored.language == .english else {
            throw CheckError.failed("Menu bar/source/language preferences did not persist")
        }
        let restoredButton = NSButton()
        let restoredPresenter = StatusItemPresenter(store: restored, button: restoredButton)
        defer { withExtendedLifetime(restoredPresenter) {} }
        restored.start()
        try await waitUntil("Restored background store did not load") { !restored.isLoading && restored.statusSummary.tokens.total == 700 }
        let restoredWriter = try FileHandle(forWritingTo: replacementFile)
        defer { try? restoredWriter.close() }
        try restoredWriter.seekToEnd()
        try restoredWriter.write(contentsOf: row("after-restart", tokens: 900))
        try await waitUntil("Monitoring did not resume after restart") { restored.statusSummary.tokens.total == 1600 && restoredButton.title.contains("R 2") }
        let missing = folder.appendingPathComponent("not-created-yet")
        restored.applySources([missing.path])
        try await waitUntil("Missing source looked like valid zero usage") { !restored.isLoading && !restored.sourceFound && restoredButton.title.contains("—") }
        try FileManager.default.createDirectory(at: missing, withIntermediateDirectories: true)
        try row("appeared-later", tokens: 1100).write(to: missing.appendingPathComponent("usage.jsonl"))
        try await waitUntil("A source created after launch was not discovered") { restored.sourceFound && restored.statusSummary.tokens.total == 1100 }
        let engine = UsageEngine()
        _ = await engine.refresh(paths: [folder.path])
        _ = await engine.snapshot(period: .daily, anchor: Date(), statusPeriod: .daily)
        let builds = await engine.reportBuildCount
        _ = await engine.refresh(paths: [folder.path])
        _ = await engine.snapshot(period: .daily, anchor: Date(), statusPeriod: .daily)
        guard await engine.reportBuildCount == builds else { throw CheckError.failed("Idle refresh rebuilt unchanged reports") }
        let store = UsageStore(previewEvents: [], anchor: Date(), period: .daily)
        for name in ["status", "refresh", "settings", "more", "previous", "next", "privacy", "folder", "power", "warning", "check", "calendar"] { _ = TallyAssets.glyph(name) }
        let view = NSHostingView(rootView: DashboardView(store: store, onSettings: {}, animateOnAppear: false))
        view.sizingOptions = []
        view.frame = NSRect(x: 0, y: 0, width: 400, height: 500)
        view.layoutSubtreeIfNeeded()
        guard view.frame.size == CGSize(width: 400, height: 500) else { throw CheckError.failed("Native hosting view expanded beyond the screen-sized container") }
        return ["backgroundStatusChain": true, "openWriterAppends": 3, "updatedTokenTotal": 6500, "maxOpenWriterLatencySeconds": maximumLatency,
                "newNestedOpenLog": true, "rapidNavigation": true, "midnightRollover": true,
                "preferencesRestored": true, "sourceSwitchAndRestart": true, "idleReportRebuilds": 0,
                "missingSourceRecovery": true,
                "nativeHostFrame": ["width": 400, "height": 500], "allAssetsLoaded": true,
                "scope": "In-process native views and synthetic logs; no desktop interaction or screen capture"]
    }

    private static func waitUntil(_ message: String, condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(8)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
        guard condition() else { throw CheckError.failed(message) }
    }

    private static func measure() async throws -> [String: Any] {
        let arguments = ProcessInfo.processInfo.arguments
        let paths: [String]
        if let index = arguments.firstIndex(of: "--source"), arguments.indices.contains(index + 1) {
            paths = arguments[index + 1].split(separator: ",").map(String.init)
        } else { paths = LogIndex.defaultSources }
        let cache = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CodexTally/usage-index-v1.json")
        let engine = UsageEngine(cacheURL: paths == LogIndex.defaultSources ? cache : nil)
        let started = Date()
        let initial = await engine.refresh(paths: paths)
        let snapshot = await engine.snapshot(period: .daily, anchor: Date(), statusPeriod: .daily)
        let warmup = Date().timeIntervalSince(started)
        let indexMemory = residentMB()
        let store = UsageStore(previewEvents: [], anchor: Date(), period: .daily)
        let view = NSHostingView(rootView: DashboardView(store: store, onSettings: {}, animateOnAppear: false).frame(width: 400, height: 640))
        view.frame = NSRect(x: 0, y: 0, width: 400, height: 640)
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1))
        var fileEvents = 0
        let monitor = UsageMonitor { changed in
            fileEvents += 1
            Task {
                _ = await engine.refresh(paths: paths, changedFiles: changed)
                _ = await engine.snapshot(period: .daily, anchor: Date(), statusPeriod: .daily)
            }
        }
        monitor.start(paths: paths)
        monitor.updateWatchedFiles(initial.watchPaths)
        defer { monitor.stop() }
        let cpuStart = cpuSeconds()
        let wallStart = Date()
        let builds = await engine.reportBuildCount
        try await Task.sleep(for: .seconds(12))
        return ["scope": "Native offscreen UI + real local index; excludes desktop compositing", "warmupSeconds": warmup,
                "sampleSeconds": Date().timeIntervalSince(wallStart), "cpuPercentOfOneCore": (cpuSeconds() - cpuStart) / Date().timeIntervalSince(wallStart) * 100,
                "residentMB": residentMB(), "indexResidentMB": indexMemory, "logFiles": initial.fileCount, "requestsInSelectedDay": snapshot.report.summary.requests,
                "fileEventBatches": fileEvents, "reportRebuildsDuringSample": await engine.reportBuildCount - builds]
    }

    private static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }

    private static func residentMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : 0
    }

    private enum CheckError: LocalizedError {
        case failed(String)
        var errorDescription: String? { if case .failed(let message) = self { return message }; return nil }
    }
}
