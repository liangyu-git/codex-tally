import AppKit
import SwiftUI
import UsageCore

@MainActor
final class StatusPanelController {
    private let panel: DismissablePanel
    private var outsideClick: Any?
    private var localClick: Any?
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var anchor = CGRect.zero
    private weak var anchorWindow: NSWindow?
    private let makeContent: () -> NSView
    var onVisibilityChange: ((Bool) -> Void)?
    var isVisible: Bool { panel.isVisible }

    init<Content: View>(@ViewBuilder content: @escaping () -> Content) {
        panel = DismissablePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        makeContent = {
            let hosting = NSHostingView(rootView: content().clipShape(RoundedRectangle(cornerRadius: 18)))
            hosting.sizingOptions = []
            hosting.autoresizingMask = [.width, .height]
            return hosting
        }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.onDismiss = { [weak self] in self?.close() }
        for name in [NSApplication.didResignActiveNotification, NSApplication.didChangeScreenParametersNotification] {
            lifecycleObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            })
        }
    }

    func toggle(from button: NSStatusBarButton) {
        if panel.isVisible { close(); return }
        guard let window = button.window, let screen = window.screen else { return }
        anchorWindow = window
        anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let frame = PanelGeometry.frame(anchor: anchor, visibleFrame: screen.visibleFrame)
        panel.contentView = makeContent()
        panel.setFrame(frame, display: true)
        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = reducedMotion ? 1 : 0
        panel.makeKeyAndOrderFront(nil)
        if !reducedMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        onVisibilityChange?(true)
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        localClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window !== self.panel, event.window !== self.anchorWindow {
                    let point = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
                    if !self.anchor.contains(point) { self.close() }
                }
            }
            return event
        }
    }

    func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        panel.contentView = nil
        anchorWindow = nil
        if let outsideClick { NSEvent.removeMonitor(outsideClick); self.outsideClick = nil }
        if let localClick { NSEvent.removeMonitor(localClick); self.localClick = nil }
        onVisibilityChange?(false)
    }
}

@MainActor
private final class DismissablePanel: NSPanel {
    var onDismiss: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onDismiss?() }
}
