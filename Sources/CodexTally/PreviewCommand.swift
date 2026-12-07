import AppKit
import SwiftUI
import UsageCore

/// Offscreen native rendering; no visible windows or desktop capture.
@MainActor
enum PreviewCommand {
    static func run() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "--render-preview"), arguments.indices.contains(index + 1) else { return }
        let directory = URL(fileURLWithPath: arguments[index + 1])
        let height = arguments.firstIndex(of: "--height").flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil } ?? 640
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            NSApplication.shared.setActivationPolicy(.prohibited)
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: Date())
            let anchor = calendar.date(byAdding: .day, value: -1, to: today)!
            var events: [UsageEvent] = []
            for day in -20...(-1) {
                let start = calendar.date(byAdding: .day, value: day, to: today)!
                for hour in 0..<24 where hour >= 7 && hour <= 22 {
                    let hourSeed: Int = hour * 17
                    let daySeed: Int = Swift.abs(day) * 31
                    let seed: Int = (hourSeed + daySeed) % 89 + 12
                    let input: Int64 = Int64(seed) * 1267
                    events.append(.init(id: "preview-\(day)-\(hour)",
                        date: calendar.date(byAdding: .hour, value: hour, to: start)!, sessionID: "preview-\(day)",
                        model: hour % 3 == 0 ? "gpt-5.2-codex" : "gpt-6.1-sol",
                        tokens: .init(input: input, cached: input * 7 / 10, output: input / 16)))
                }
            }
            var manifest: [String: Any] = [:]
            for period in UsagePeriod.allCases {
                for dark in [false, true] {
                    let store = UsageStore(previewEvents: events, anchor: anchor, period: period)
                    if arguments.contains("--english") { store.language = .english }
                    manifest[period.rawValue] = ["tokens": StatusConfiguration().title(summary: store.report.summary),
                        "tokensAndCost": StatusConfiguration(metrics: [.tokens, .cost]).title(summary: store.report.summary)]
                    let view = DashboardView(store: store, onSettings: {}, animateOnAppear: false).frame(width: 400, height: height)
                        .environment(\.colorScheme, dark ? .dark : .light)
                    let name = "\(period.rawValue)-\(dark ? "dark" : "light").png"
                    try capture(view, size: CGSize(width: 400, height: height), dark: dark,
                                to: directory.appendingPathComponent(name))
                }
            }
            for combined in [false, true] {
                let store = UsageStore(previewEvents: events, anchor: anchor, period: .daily)
                if arguments.contains("--english") { store.language = .english }
                if combined { store.statusConfiguration = .init(metrics: [.tokens, .cost]) }
                let view = VStack(alignment: .leading, spacing: 18) {
                    HStack { TallyBrand(size: 34); Text(store.text("自訂選單列", "Customize menu bar")).font(.system(size: 18, weight: .semibold)); Spacer() }
                    StatusCustomizationView(store: store)
                }.padding(24).frame(width: 460, height: 380).background(Color(nsColor: .windowBackgroundColor))
                try capture(view, size: CGSize(width: 460, height: 380), dark: true,
                            to: directory.appendingPathComponent(combined ? "status-combined.png" : "status-default.png"))
            }
            try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys]).write(to: directory.appendingPathComponent("manifest.json"))
            let settingsStore = UsageStore(previewEvents: events, anchor: anchor, period: .daily)
            if arguments.contains("--english") { settingsStore.language = .english }
            try capture(PreferencesView(store: settingsStore), size: CGSize(width: 500, height: 800), dark: true,
                        to: directory.appendingPathComponent("settings.png"))
            print("Rendered synthetic-data previews to \(directory.path). No user logs or screen capture used.")
        } catch { print("Preview rendering failed: \(error.localizedDescription)"); exit(1) }
    }

    private static func capture<Content: View>(_ content: Content, size: CGSize, dark: Bool, to url: URL) throws {
        let hosting = NSHostingView(rootView: content.environment(\.displayScale, 2).environment(\.colorScheme, dark ? .dark : .light))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        defer { window.contentView = nil; window.close() }
        hosting.frame = CGRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        hosting.layoutSubtreeIfNeeded()
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { throw CocoaError(.fileWriteUnknown) }
        bitmap.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url)
    }

}
