import Foundation

/// Slugs follow the AnyRouter web app (provider aliases and model families), so both apps agree.
enum ModelBrand: Equatable {
    case asset(String)
    /// The catalog's logo, and the symbol that stands in until it is there.
    case remote(URL, fallback: String)
    case symbol(String)
    case tile(String)

    static let anyRouterMark = "BrandMark"
    static let unknown = ModelBrand.symbol("cube")

    /// The brand table. One checked-in file (`Design/model-brands.json`) that `scripts/logo-coverage.py` reads too.
    static let table = BrandTable.bundled

    static let bundledSlugs = Set(table.brands.keys)

    static func resolve(_ model: ModelDescriptor) -> ModelBrand {
        // A catalog family's logo, so "Meta-Llama-3.1-8B" and "Llama-3.2-3B" show the same mark.
        if let key = model.familyLogo, let mark = logo(slug(owner: key, bareName: key)) { return mark }
        let mark = resolve(id: model.id, source: model.source)
        // A bundled mark is there at once, offline and in color. The catalog's logo is for an owner without one.
        if case .symbol(let letter) = mark, let url = model.cloud?.logoURL { return .remote(url, fallback: letter) }
        return mark
    }

    static func resolve(id: String) -> ModelBrand {
        let source: ModelSource
        if id.hasPrefix("apple/") { source = .apple }
        else if id.hasPrefix("gguf/") { source = .gguf }
        else if id.hasPrefix("mlx/") { source = .mlx }
        else { source = .anyrouter }
        return resolve(id: id, source: source)
    }

    private static func resolve(id: String, source: ModelSource) -> ModelBrand {
        switch source {
        case .apple:
            return .symbol("apple.logo")
        case .anyrouter:
            let wire = id.hasPrefix("anyrouter/") ? String(id.dropFirst("anyrouter/".count)) : id
            let owner = wire.split(separator: "/").first.map(String.init) ?? ""
            if owner == "anyrouter" { return .asset(anyRouterMark) }
            return logo(slug(owner: owner, bareName: bare(wire))) ?? tile(bare(wire)) ?? monogram(owner)
        case .gguf, .mlx:
            // "gguf/org/repo/file.gguf" and "mlx/org/repo": the repo name carries the family.
            let parts = id.split(separator: "/").map(String.init)
            let repo = parts.count > 2 ? parts[2] : (parts.last ?? "")
            let owner = parts.count > 1 ? parts[1] : ""
            let byFamily = logo(slug(owner: "", bareName: repo.lowercased()))
            let byOwner = logo(slug(owner: owner, bareName: ""))
            return byFamily ?? byOwner ?? tile(repo) ?? monogram(repo)
        }
    }

    static func slug(owner: String, bareName: String) -> String? {
        let key = owner.lowercased()
        if !key.isEmpty {
            let mapped = table.aliases[key] ?? key
            if bundledSlugs.contains(mapped) { return mapped }
        }
        let name = bareName.lowercased()
        return table.families.first { name.hasPrefix($0.prefix) }?.slug
    }

    static func monogram(_ name: String) -> ModelBrand {
        guard let first = name.lowercased().first, first.isASCII, first.isLetter else { return unknown }
        return .symbol("\(first).circle.fill")
    }

    static func tile(_ name: String) -> ModelBrand? {
        let name = name.lowercased()
        return table.symbols.first { name.hasPrefix($0.prefix) }.map { .tile($0.symbol) }
    }

    static func colorAsset(for asset: String, dark: Bool) -> String? {
        guard asset.hasPrefix("Logo-"), let mode = table.colorMarks[String(asset.dropFirst("Logo-".count))] else { return nil }
        return dark && mode == .light ? nil : "LogoColor-" + String(asset.dropFirst("Logo-".count))
    }

    private static func logo(_ slug: String?) -> ModelBrand? {
        guard let slug else { return nil }
        return ModelBrand.asset("Logo-\(slug)")
    }

    private static func bare(_ wire: String) -> String {
        wire.split(separator: "/").last.map(String.init) ?? wire
    }
}

struct BrandTable: Decodable, Equatable, Sendable {
    struct Family: Decodable, Equatable, Sendable {
        let prefix: String
        let slug: String
    }

    let brands: [String: String]
    let aliases: [String: String]
    let families: [Family]
    /// Owners reviewed as having no public mark. They show a monogram. Read by the coverage test and script.
    let noMark: [String]
    /// Model families with no lobe-icons mark, shown as an SF Symbol tile. The coverage script accepts them.
    let symbols: [SymbolFamily]
    let colorMarks: [String: ColorMode]

    enum ColorMode: String, Decodable, Sendable {
        case any
        /// The color mark has black in it, which vanishes in dark mode: draw the single-color mark there.
        case light
    }

    struct SymbolFamily: Decodable, Equatable, Sendable {
        let prefix: String
        let symbol: String
    }

    /// A missing or malformed file is a build defect, so it stops loudly; every test run loads it.
    static let bundled: BrandTable = {
        let url = Bundle.main.url(forResource: "model-brands", withExtension: "json")!
        return try! JSONDecoder().decode(BrandTable.self, from: Data(contentsOf: url))
    }()
}
