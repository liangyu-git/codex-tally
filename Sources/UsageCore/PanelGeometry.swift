import Foundation
import CoreGraphics

public enum PanelGeometry {
    public static func frame(anchor: CGRect, visibleFrame: CGRect,
                             preferredSize: CGSize = CGSize(width: 400, height: 640), inset: CGFloat = 8) -> CGRect {
        let safe = visibleFrame.insetBy(dx: min(inset, visibleFrame.width / 4), dy: min(inset, visibleFrame.height / 4))
        let width = min(max(1, preferredSize.width), safe.width)
        let top = min(safe.maxY, max(safe.minY + 1, anchor.minY - inset))
        let height = min(max(1, preferredSize.height), top - safe.minY)
        let x = min(max(anchor.maxX - width, safe.minX), safe.maxX - width)
        return CGRect(x: x, y: top - height, width: width, height: height)
    }
}
