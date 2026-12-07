import AppKit
import SwiftUI
import UsageCore

@main
struct CodexTallyMain {
    @MainActor static func main() {
        if ProcessInfo.processInfo.arguments.contains("--report") { ReportCommand.run() }
        if ProcessInfo.processInfo.arguments.contains("--render-preview") { PreviewCommand.run(); return }
        if ProcessInfo.processInfo.arguments.contains("--verify-runtime") { RuntimeCommand.run(benchmark: false) }
        if ProcessInfo.processInfo.arguments.contains("--benchmark") { RuntimeCommand.run(benchmark: true) }
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var item: NSStatusItem!
    private var statusPanel: StatusPanelController!
    private var store: UsageStore!
    private var statusPresenter: StatusItemPresenter?
    private var settingsWindow: NSWindow?
    private var dashboardWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = UsageStore()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = TallyAssets.glyph("status")
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(togglePopover)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("Codex Tally")
            statusPresenter = StatusItemPresenter(store: store, button: button)
        }
        statusPanel = StatusPanelController { [weak self] in if let self { self.panel } }
        store.start()
        if ProcessInfo.processInfo.arguments.contains("--show") {
            showDashboardWindow()
        }
    }

    private var panel: some View {
        DashboardView(store: store, onSettings: { [weak self] in self?.openSettings() })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var panelHeight: CGFloat {
        let screen = item?.button?.window?.screen ?? NSScreen.main
        return min(640, (screen?.visibleFrame.height ?? 800) - 16)
    }

    @objc private func togglePopover() {
        guard let button = item.button else { return }
        statusPanel.toggle(from: button)
        if statusPanel.isVisible { store.refresh() }
    }

    private func openSettings() {
        statusPanel.close()
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: PreferencesView(store: store))
            let window = NSWindow(contentViewController: controller)
            window.title = "Codex Tally · " + store.text("設定", "Settings")
            window.styleMask = [.titled, .closable, .miniaturizable]
            let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
            window.setContentSize(NSSize(width: min(500, visible.width - 40), height: min(700, visible.height - 80)))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showDashboardWindow() {
        let window = NSWindow(contentViewController: NSHostingController(rootView: panel))
        window.title = "Codex Tally"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.setContentSize(NSSize(width: 420, height: panelHeight))
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        dashboardWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) { store.stop() }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === settingsWindow {
            window.contentView = nil
            settingsWindow = nil
        }
    }
}
