import Foundation

public struct PricingCatalog: Codable, Sendable {
    public var updatedAt: String
    public var source: String
    public var models: [String: [String: Double]]

    public static let bundled: Self = {
        // SwiftPM's generated accessor searches beside the executable during development.
        // Distributed .apps carry the resource bundle in Contents/Resources.
        let appBundle = Bundle.main.resourceURL?.appendingPathComponent("CodexTally_UsageCore.bundle")
        let resourceBundle = appBundle.flatMap(Bundle.init(url:)) ?? Bundle.module
        guard let url = resourceBundle.url(forResource: "pricing", withExtension: "json"),
              let data = try? Data(contentsOf: url), let catalog = try? JSONDecoder().decode(Self.self, from: data) else {
            return .init(updatedAt: "unavailable", source: "", models: [:])
        }
        return catalog
    }()

    public init(updatedAt: String, source: String, models: [String: [String: Double]]) {
        self.updatedAt = updatedAt; self.source = source; self.models = models
    }

    public func cost(for event: UsageEvent) -> Double? {
        var model = event.model.lowercased()
        if model.hasPrefix("openai/") { model.removeFirst(7) }
        // Only explicit dataset keys and dated variants are resolved. Unknown models stay unpriced.
        var rates = models[model]
        if rates == nil, model.count > 11 {
            let suffix = String(model.suffix(11))
            if suffix.range(of: #"^-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil {
                rates = models[String(model.dropLast(11))]
            }
        }
        guard let rates else { return nil }
        let tierSuffix: String = switch event.tier {
        case "priority", "fast": "_priority"
        case "flex": "_flex"
        case "ultrafast": "_ultrafast"
        default: ""
        }
        let longSuffix = event.tokens.input > 272_000 && rates["input_cost_per_token_above_272k_tokens"] != nil
            ? "_above_272k_tokens" : ""
        func rate(_ key: String) -> Double? {
            rates[key + longSuffix + tierSuffix] ?? rates[key + longSuffix] ?? rates[key + tierSuffix] ?? rates[key]
        }
        guard let input = rate("input_cost_per_token"), let output = rate("output_cost_per_token") else { return nil }
        let cached = rate("cache_read_input_token_cost") ?? input
        // Reasoning is already contained in output; cached input is already contained in input.
        return Double(event.tokens.uncached) * input + Double(event.tokens.cached) * cached + Double(event.tokens.output) * output
    }
}
