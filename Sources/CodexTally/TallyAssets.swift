import AppKit
import SwiftUI

@MainActor
enum TallyAssets {
    private static let bundle: Bundle = {
        if let url = Bundle.main.resourceURL?.appendingPathComponent("CodexTally_CodexTally.bundle"), let bundle = Bundle(url: url) { return bundle }
        return .module
    }()
    static let brand: NSImage = load("AppIcon", directory: "Brand", template: false)
    private static var glyphs: [String: NSImage] = [:]

    static func glyph(_ name: String) -> NSImage {
        if let image = glyphs[name] { return image }
        let image = load(name, directory: "Icons", template: true)
        glyphs[name] = image
        return image
    }

    private static func load(_ name: String, directory: String, template: Bool) -> NSImage {
        guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: directory),
              let image = NSImage(contentsOf: url) else { preconditionFailure("Missing bundled asset: \(directory)/\(name).png") }
        image.isTemplate = template
        if template { image.size = NSSize(width: 18, height: 18) }
        return image
    }
}

struct TallyGlyph: View {
    var name: String
    var size: CGFloat = 14
    var body: some View {
        Image(nsImage: TallyAssets.glyph(name)).resizable().renderingMode(.template)
            .interpolation(.high).frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct TallyBrand: View {
    var size: CGFloat = 34
    var body: some View {
        Image(nsImage: TallyAssets.brand).resizable().interpolation(.high)
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}
