import AppKit
import CoreServices
import UsageCore
import Darwin

@MainActor
final class UsageMonitor {
    private var stream: FSEventStreamRef?
    private var fallback: Timer?
    private var observers: [NSObjectProtocol] = []
    private let onChange: (Set<String>?) -> Void
    private var logRoots: [String] = []
    private var fileWatches: [String: DispatchSourceFileSystemObject] = [:]
    private var pendingChanges = Set<String>()
    private var pendingFullScan = false
    private var delivery: Task<Void, Never>?

    init(onChange: @escaping (Set<String>?) -> Void) { self.onChange = onChange }

    func start(paths: [String]) {
        stop()
        let roots = paths.map(SourcePath.canonical)
        let streamRoots = Array(Set(roots.map { path in
            var existing = path
            while !FileManager.default.fileExists(atPath: existing), existing != "/" {
                existing = (existing as NSString).deletingLastPathComponent
            }
            return existing
        }))
        logRoots = roots.flatMap { root -> [String] in
            let children = ["sessions", "archived_sessions"].map { root + "/" + $0 }
            return children.contains(where: { FileManager.default.fileExists(atPath: $0) }) ? children : [root]
        }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        stream = FSEventStreamCreate(nil, { _, context, count, rawPaths, flags, _ in
            guard let context else { return }
            let paths = unsafeBitCast(rawPaths, to: NSArray.self) as? [String] ?? []
            MainActor.assumeIsolated {
                let monitor = Unmanaged<UsageMonitor>.fromOpaque(context).takeUnretainedValue()
                var changed = Set<String>()
                var fullScan = false
                for index in 0..<min(count, paths.count) {
                    if flags[index] & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged | kFSEventStreamEventFlagMustScanSubDirs) != 0 { fullScan = true }
                    guard monitor.logRoots.contains(where: { paths[index] == $0 || paths[index].hasPrefix($0 + "/") }) else { continue }
                    if flags[index] & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir) != 0 { fullScan = true }
                    if paths[index].hasSuffix(".jsonl") || paths[index].hasSuffix(".jsonl.zst") { changed.insert(paths[index]) }
                }
                if fullScan || !changed.isEmpty { monitor.schedule(fullScan ? nil : changed) }
            }
        }, &context, streamRoots as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.6,
        FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            if !FSEventStreamStart(stream) { FSEventStreamInvalidate(stream); FSEventStreamRelease(stream); self.stream = nil }
        }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange(nil) }
        }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        fallback = timer
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange(nil) }
        })
        for name in [NSNotification.Name.NSCalendarDayChanged, NSNotification.Name.NSSystemTimeZoneDidChange] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onChange(nil) }
            })
        }
    }

    /// FSEvents can defer writes until an open rollout closes. Vnode notifications
    /// cover ongoing writes without polling; cap descriptors for very large histories.
    func updateWatchedFiles(_ paths: [String]) {
        let wanted = Set(paths.prefix(32).map(SourcePath.canonical))
        for path in Set(fileWatches.keys).subtracting(wanted) {
            fileWatches.removeValue(forKey: path)?.cancel()
        }
        for path in wanted where fileWatches[path] == nil {
            let descriptor = open(path, O_EVTONLY | O_CLOEXEC)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
                eventMask: [.write, .extend, .rename, .delete, .revoke], queue: .main)
            source.setEventHandler { [weak self, weak source] in
                MainActor.assumeIsolated {
                    guard let self, let source else { return }
                    if !source.data.intersection([.rename, .delete, .revoke]).isEmpty {
                        self.fileWatches.removeValue(forKey: path)?.cancel()
                        self.schedule(nil)
                    } else { self.schedule([path]) }
                }
            }
            source.setCancelHandler { close(descriptor) }
            fileWatches[path] = source
            source.resume()
        }
    }

    private func schedule(_ changed: Set<String>?) {
        if let changed { pendingChanges.formUnion(changed) } else { pendingFullScan = true }
        guard delivery == nil else { return }
        delivery = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self else { return }
            let changes = pendingFullScan ? nil : pendingChanges
            pendingChanges = []; pendingFullScan = false; delivery = nil
            onChange(changes)
        }
    }

    func stop() {
        delivery?.cancel(); delivery = nil
        pendingChanges = []; pendingFullScan = false
        for source in fileWatches.values { source.cancel() }
        fileWatches.removeAll()
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream); self.stream = nil }
        fallback?.invalidate(); fallback = nil
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observers.removeAll()
    }
}
