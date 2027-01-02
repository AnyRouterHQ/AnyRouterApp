import Foundation

struct ModelsResponse: Decodable {
    /// What the app reads. The catalog then leaves out the rest, which is three quarters of it. Every key of `Item` is
    /// here, or it would read as absent (`id` always comes).
    static let fields = [
        "architecture", "can_route", "can_route_reason", "capabilities", "category", "context_length", "created",
        "description", "knowledge_cutoff", "members", "name", "pricing", "provider", "providers", "reasoning",
        "supported_parameters", "top_provider", "logos",
    ]

    static func url(_ base: URL) -> URL {
        base.appending(path: "models").appending(queryItems: [URLQueryItem(name: "fields", value: fields.joined(separator: ","))])
    }

    /// The models in a catalog body, by kind. Nil when it is not a catalog.
    static func models(in body: Data, usable: Bool) -> [ModelKind: [ModelDescriptor]]? {
        try? JSONDecoder().decode(ModelsResponse.self, from: body).descriptorsByKind(usable: usable)
    }

    struct Item: Decodable {
        var id: String
        var name: String?
        var category: String?
        var description: String?
        var contextLength: Int?
        var capabilities: [String]?
        var supportedParameters: [String]?
        var architecture: Architecture?
        var created: Double?
        var providers: [String]?
        var members: [Member]?
        var pricing: Pricing?
        var canRoute: Bool?
        var canRouteReason: String?
        var logos: Logos?
        var provider: LenientString?
        var knowledgeCutoff: LenientString?
        var topProvider: TopProvider?
        var reasoning: Reasoning?

        /// The provider's mark, an SVG. Read leniently, like `Reasoning`.
        struct Logos: Decodable {
            let provider: URL?

            enum CodingKeys: String, CodingKey { case provider }

            init(from decoder: Decoder) throws {
                let values = try? decoder.container(keyedBy: CodingKeys.self)
                provider = try? values?.decode(URL.self, forKey: .provider)
            }
        }

        /// The effort levels the model takes, and the one it uses when a request names none. Read leniently: an entry
        /// that fails to decode is dropped from the list.
        struct Reasoning: Decodable {
            let levels: [String]?
            let defaultLevel: String?

            enum CodingKeys: String, CodingKey {
                case levels
                case defaultLevel = "default"
            }

            init(from decoder: Decoder) throws {
                let values = try? decoder.container(keyedBy: CodingKeys.self)
                levels = try? values?.decode([String].self, forKey: .levels)
                defaultLevel = try? values?.decode(String.self, forKey: .defaultLevel)
            }
        }

        struct TopProvider: Decodable {
            var maxCompletionTokens: Amount?

            enum CodingKeys: String, CodingKey { case maxCompletionTokens = "max_completion_tokens" }
        }

        struct Architecture: Decodable {
            var inputModalities: [String]?
            var outputModalities: [String]?

            enum CodingKeys: String, CodingKey {
                case inputModalities = "input_modalities"
                case outputModalities = "output_modalities"
            }
        }

        struct Member: Decodable {}

        /// Prices are USD per 1M tokens. The catalog sends numbers and strings, so both parse.
        struct Pricing: Decodable {
            var prompt: Amount?
            var completion: Amount?
            var inputPer1M: Amount?
            var outputPer1M: Amount?
            var inputCacheReadPer1M: Amount?
            var billing: String?

            enum CodingKeys: String, CodingKey {
                case prompt, completion, billing
                case inputPer1M = "input_per_1m"
                case outputPer1M = "output_per_1m"
                case inputCacheReadPer1M = "input_cache_read_per_1m"
            }
        }

        enum CodingKeys: String, CodingKey, CaseIterable {
            case id, name, category, description, capabilities, architecture, created, providers, members, pricing, logos, provider, reasoning
            case contextLength = "context_length"
            case knowledgeCutoff = "knowledge_cutoff"
            case topProvider = "top_provider"
            case supportedParameters = "supported_parameters"
            case canRoute = "can_route"
            case canRouteReason = "can_route_reason"
        }

        /// `can_route` is worked out for the caller's key. Without a key it only says what an anonymous caller may use,
        /// so a signed-out list reads every routable model as usable: the sign-in sheet explains the rest.
        func cloudInfo(signedIn: Bool) -> CloudInfo {
            let input = pricing?.inputPer1M?.value ?? pricing?.prompt?.value
            let output = pricing?.outputPer1M?.value ?? pricing?.completion?.value
            let billing = CloudBilling(rawValue: pricing?.billing ?? "") ?? .unknown
            let availability: CloudAvailability
            switch (canRoute, canRouteReason) {
            case (false, "no_route"): availability = .noRoute
            case (false, "disabled"): availability = .disabled
            case (false, _): availability = signedIn ? .needsKey : .usable
            default: availability = .usable
            }
            let tags = Set(capabilities ?? [])
            let parameters = Set(supportedParameters ?? [])
            return CloudInfo(
                pricing: CloudPricing(
                    input: input, output: output,
                    cacheRead: pricing?.inputCacheReadPer1M?.value, billing: billing),
                availability: availability,
                upstreamCount: providers?.count,
                memberCount: members?.count,
                supportsVision: tags.contains("vision") || (architecture?.inputModalities ?? []).contains("image"),
                supportsReasoning: tags.contains("reasoning")
                    || !parameters.isDisjoint(with: ["reasoning", "reasoning_effort", "include_reasoning"]),
                created: created.map { Date(timeIntervalSince1970: $0) },
                logoURL: logos?.provider,
                providerName: provider?.value,
                knowledgeCutoff: knowledgeCutoff?.value,
                upstreamNames: providers,
                maxOutputTokens: topProvider?.maxCompletionTokens?.value.map { NSDecimalNumber(decimal: $0).intValue },
                thinkingEffort: thinkingEffort)
        }

        /// Nil unless the switch changes the answer: the model takes `reasoning_effort`, and a high effort is one of its
        /// levels and more than it uses by itself. Anthropic's chat endpoint ignores the field.
        private var thinkingEffort: String? {
            guard supportedParameters?.contains("reasoning_effort") == true, !id.hasPrefix("anthropic/") else { return nil }
            guard let levels = reasoning?.levels else { return "high" }
            let isLowByDefault = ["none", "minimal", "low", "medium"].contains(reasoning?.defaultLevel)
            return levels.contains("high") && isLowByDefault ? "high" : nil
        }

        /// This entry as a descriptor of `kind`. Every kind gets the same cloud info, so the picker shows prices and logos.
        /// Ids follow one rule (`anyrouter/anyrouter/decision`); a request sends the `wireID`.
        func descriptor(_ kind: ModelKind, usable: Bool) -> ModelDescriptor {
            let info = cloudInfo(signedIn: usable)
            return ModelDescriptor(
                id: "anyrouter/\(id)",
                source: .anyrouter,
                displayName: name ?? id,
                contextLength: contextLength,
                capabilities: capabilityTags(kind),
                sizeBytes: nil,
                isInstalled: usable && info.availability == .usable,
                summary: description,
                cloud: info,
                inputModalities: Self.modalities(architecture?.inputModalities),
                outputModalities: Self.modalities(architecture?.outputModalities)
            )
        }

        private static func modalities(_ names: [String]?) -> Set<Modality>? {
            guard let names else { return nil }
            return Set(names.map { Modality(rawValue: $0) })
        }

        /// Chat keeps the catalog's tags, normalized. A decision model is `decision`, plus `vision` when it reads images,
        /// so a photo leaves out the ones that cannot. Every other kind is tagged with its kind.
        private func capabilityTags(_ kind: ModelKind) -> ModelCapabilities {
            let inputs = architecture?.inputModalities ?? []
            switch kind {
            case .chat:
                return ModelCapabilities(ModelsResponse.normalized(
                    capabilities ?? ["chat"], supportedParameters: supportedParameters ?? [], inputModalities: inputs))
            case .decision:
                var tags = ModelCapabilities(["decision"])
                if inputs.contains("image") { tags.insert(.vision) }
                return tags
            default:
                return ModelCapabilities([kind.rawValue])
            }
        }

        var kind: ModelKind {
            ModelKind.classify(
                category: category,
                inputModalities: architecture?.inputModalities ?? [],
                outputModalities: architecture?.outputModalities ?? [],
                capabilities: capabilities ?? [],
                supportedParameters: supportedParameters ?? [])
        }
    }

    var data: [Item]

    /// Every entry as a descriptor, grouped by kind, in catalog order. `.other` is left out: an entry no rule recognises
    /// is never listed. `isInstalled` means usable now, so it follows the sign-in state.
    func descriptorsByKind(usable: Bool) -> [ModelKind: [ModelDescriptor]] {
        var lists: [ModelKind: [ModelDescriptor]] = [:]
        for item in data {
            let kind = item.kind
            if kind == .other { continue }
            lists[kind, default: []].append(item.descriptor(kind, usable: usable))
        }
        return lists
    }

    func descriptors(usable: Bool) -> [ModelDescriptor] {
        guard let chat = descriptorsByKind(usable: usable)[.chat] else { return [] }
        return chat
    }

    private enum CodingKeys: String, CodingKey { case data }

    /// Moves past an entry that failed to decode, which a failed `decode` does not do by itself.
    private struct Discarded: Decodable {
        init(from decoder: Decoder) throws {}
    }

    init(from decoder: Decoder) throws {
        var list = try decoder.container(keyedBy: CodingKeys.self).nestedUnkeyedContainer(forKey: .data)
        var items: [Item] = []
        while !list.isAtEnd {
            if let item = try? list.decode(Item.self) {
                items.append(item)
            } else {
                _ = try? list.decode(Discarded.self)
            }
        }
        data = items
    }

    struct LenientString: Decodable {
        let value: String?

        init(from decoder: Decoder) throws {
            value = try? decoder.singleValueContainer().decode(String.self)
        }
    }

    struct Amount: Decodable {
        let value: Decimal?

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Double.self) {
                value = Decimal(string: "\(number)")
            } else if let text = try? container.decode(String.self) {
                value = Decimal(string: text)
            } else {
                value = nil
            }
        }
    }

    /// The catalog tags tool support as `function-calling`; the app asks for `tools`.
    /// A model that lists `tools` among its supported request parameters can call tools too.
    /// A model whose input modalities include `image` can see photos.
    static func normalized(_ tags: [String], supportedParameters: [String] = [], inputModalities: [String] = []) -> Set<String> {
        var set = Set(tags)
        if inputModalities.contains("image") { set.insert("vision") }
        if !set.isDisjoint(with: ["function-calling", "function_calling", "tool-use", "tool_use"])
            || supportedParameters.contains("tools") {
            set.insert("tools")
        }
        return set
    }
}
