import Foundation

struct ModelRowModel: Equatable, Identifiable {
    var id: String
    var title: String
    var details: [String]
    var brand: ModelBrand
    var isDimmed: Bool
    var needsKey: Bool
    var capabilities: [RowCapability] = []
    var isFree = false
    var usage: ModelUsage? = nil
    /// A line of its own under the details, so a long detail line never cuts it: the fit warning of a local model.
    var note: String? = nil

    var supportsVision: Bool { capabilities.contains(.vision) }

    var detailLine: String { details.joined(separator: " · ") }

    var detailsAfterBadge: String { details.dropFirst(isFree ? 1 : 0).joined(separator: " · ") }

    /// "#1" for the most used models. Further down the ranking a number says little.
    var rankText: String? {
        guard let usage, usage.rank <= PickerRow.rankedCount else { return nil }
        return "#\(usage.rank)"
    }
}

enum RowCapability: String, CaseIterable, Identifiable, Sendable {
    case vision, reasoning, tools

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .vision: "eye"
        case .reasoning: "brain"
        case .tools: "wrench"
        }
    }

    var title: String {
        switch self {
        case .vision: "Sees images"
        case .reasoning: "Reasons step by step"
        case .tools: "Uses tools"
        }
    }

    static func of(_ model: ModelDescriptor) -> [RowCapability] {
        allCases.filter { $0.isSupported(by: model) }
    }

    private func isSupported(by model: ModelDescriptor) -> Bool {
        switch self {
        case .vision: return model.supportsVision
        case .reasoning: return model.capabilities.contains(.reasoning) || model.cloud?.supportsReasoning == true
        case .tools: return model.capabilities.contains(.tools)
        }
    }
}

enum PickerRow {
    static let needsKeyText = "Needs your provider key"
    static let unavailableText = "Unavailable"
    static let rankedCount = CloudListLogic.topCount

    static func make(_ model: ModelDescriptor, fitBadge: String? = nil, usage: ModelUsage? = nil) -> ModelRowModel {
        switch model.source {
        case .apple:
            var details = model.id == ApplePCCLogic.modelID
                ? [ApplePCCLogic.detail] + [ApplePCCLogic.contextText(model.contextLength)].compactMap { $0 }
                : []
            if !model.isInstalled { details.append(model.summary ?? "Not available on this device") }
            return ModelRowModel(
                id: model.id, title: model.shortName, details: details,
                brand: ModelBrand.resolve(model), isDimmed: !model.isInstalled, needsKey: false,
                capabilities: RowCapability.of(model))
        case .gguf, .mlx:
            // "Q4_0 QAT · 3.35 GB": the variant first, the name already says the family and size. The Local tab already
            // says on device and free; the fit warning gets its own line.
            var details: [String] = []
            if let variant = ModelShortLabel.variant(of: model) { details.append(variant) }
            if let size = model.sizeBytes { details.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) }
            return ModelRowModel(
                id: model.id, title: model.shortName, details: details,
                brand: ModelBrand.resolve(model), isDimmed: false, needsKey: false,
                capabilities: RowCapability.of(model), note: fitBadge)
        case .anyrouter:
            return cloud(model, usage: usage)
        }
    }

    private static func cloud(_ model: ModelDescriptor, usage: ModelUsage?) -> ModelRowModel {
        let info = model.cloud
        var details: [String] = []
        var isFree = false
        switch info?.availability {
        case .needsKey: details.append(needsKeyText)
        case .noRoute, .disabled: details.append(unavailableText)
        default:
            if let info, let price = PriceFormat.line(info.pricing) {
                details.append(price)
                isFree = info.pricing.isFree
            }
        }
        if let tokens = model.contextLength { details.append(PriceFormat.context(tokens)) }
        if let members = info?.memberCount, members > 0, model.isRouter {
            details.append("routes \(members) models")
        }
        let availability = info?.availability ?? .usable
        return ModelRowModel(
            id: model.id, title: title(model), details: details,
            brand: ModelBrand.resolve(model), isDimmed: availability != .usable && !model.isInstalled,
            needsKey: availability == .needsKey, capabilities: RowCapability.of(model), isFree: isFree, usage: usage)
    }

    /// AnyRouter's own presets go by their full id ("anyrouter/auto"), the way people type them in the API.
    static func title(_ model: ModelDescriptor) -> String {
        model.isRouter ? model.wireID : model.shortName
    }

    static func format(_ model: ModelDescriptor) -> String {
        let name = model.source == .gguf ? "GGUF" : "MLX"
        let text = model.id
        if model.source == .gguf,
           let range = text.range(
               of: "(?<![A-Za-z0-9])(IQ\\d(_[A-Z0-9]+)*|Q\\d(_[A-Z0-9]+)*|BF16|F16|F32)(?![A-Za-z0-9])",
               options: [.regularExpression, .caseInsensitive]) {
            return "\(name) \(text[range].uppercased())"
        }
        if model.source == .mlx,
           let range = text.range(of: "\\d+(?=-?bit)", options: [.regularExpression, .caseInsensitive]) {
            return "\(name) \(text[range])-bit"
        }
        return name
    }
}
