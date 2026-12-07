import Foundation
import CoreGraphics
import Testing
@testable import UsageCore

@Test func panelAlwaysFitsItsOwnDisplay() {
    for origin in [CGPoint.zero, CGPoint(x: -1920, y: -300), CGPoint(x: 1280, y: 900)] {
        for size in [CGSize(width: 320, height: 400), CGSize(width: 1280, height: 680), CGSize(width: 2560, height: 1400)] {
            let visible = CGRect(origin: origin, size: size)
            for fraction in stride(from: CGFloat(0), through: 1, by: 0.05) {
                let anchor = CGRect(x: visible.minX + visible.width * fraction - 20, y: visible.maxY, width: 80, height: 24)
                let frame = PanelGeometry.frame(anchor: anchor, visibleFrame: visible)
                #expect(visible.contains(frame))
                #expect(frame.maxY < anchor.minY)
                #expect(frame.height <= 640)
                #expect(frame.width <= 400)
            }
        }
    }
}

@Test func statusBarDefaultsToTodayTokensAndCannotBecomeInvisible() {
    let configuration = StatusConfiguration()
    #expect(configuration.period == .daily)
    #expect(configuration.metrics == [.tokens])
    #expect(configuration.showsIcon)
    #expect(StatusConfiguration(metrics: [], showsIcon: false).showsIcon)
    #expect(StatusConfiguration(metrics: [.tokens, .cost, .tokens, .input, .output]).metrics == [.tokens, .cost, .input])
}

@Test func statusReadoutKeepsSmallChangesVisibleAndLabelsPartialEstimates() {
    var summary = UsageSummary()
    summary.tokens = .init(input: 1_700_100_000)
    let configuration = StatusConfiguration()
    let before = configuration.title(summary: summary)
    summary.tokens.input += 100_000
    #expect(configuration.title(summary: summary) != before)
    summary.costUSD = 1.54
    summary.hasPricedUsage = true
    summary.unpricedModels = ["unknown-model"]
    let cost = StatusConfiguration(metrics: [.cost]).title(summary: summary)
    #expect(cost.contains("1.54"))
    #expect(cost.hasSuffix("*"))
    summary.hasPricedUsage = false
    #expect(StatusConfiguration(metrics: [.cost]).title(summary: summary) == "≈—")
}
