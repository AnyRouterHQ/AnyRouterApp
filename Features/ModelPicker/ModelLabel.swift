import SwiftUI

struct ModelLogo: View {
    let brand: ModelBrand
    var size: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            switch brand {
            case .asset(let name):
                if let color = ModelBrand.colorAsset(for: name, dark: colorScheme == .dark) {
                    asset(color, template: false)
                } else {
                    asset(name, template: true)
                }
            case .symbol(let name):
                Image(systemName: name).resizable().scaledToFit()
            case .tile(let name):
                Image(systemName: name)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.2)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: size * 0.22))
            case .remote(let url, let fallback):
                RemoteLogo(url: url, fallback: fallback, side: size)
            }
        }
        .frame(width: size, height: size)
        .accessibilityIdentifier("model-logo")
    }

    private func asset(_ name: String, template: Bool) -> some View {
        let image = LogoImage.make(name, side: size, template: template).map(Image.init(uiImage:)) ?? Image(name)
        return image.resizable().renderingMode(template ? .template : .original).scaledToFit()
    }
}

/// Not an `AsyncImage`: the catalog's logos are SVG, which that view cannot read.
private struct RemoteLogo: View {
    let url: URL
    let fallback: String
    let side: CGFloat
    @State private var loaded: UIImage?

    var body: some View {
        Group {
            if let image = LogoImage.drawn(url, side: side) ?? loaded {
                Image(uiImage: image)
                    .resizable()
                    .renderingMode(image.renderingMode == .alwaysTemplate ? .template : .original)
                    .scaledToFit()
            } else {
                Image(systemName: fallback).resizable().scaledToFit()
            }
        }
        .task(id: [url.absoluteString, side.description]) { loaded = await LogoImage.load(url, side: side) }
    }
}

struct ModelLabel: View {
    enum Style { case row, inline }

    let name: String
    let brand: ModelBrand
    var style: Style = .row

    @ScaledMetric(relativeTo: .body) private var rowSize: CGFloat = 22
    // 20 pt at the default size is the HIG minimum for a mark in a row (#91); it grows with Dynamic Type.
    @ScaledMetric(relativeTo: .footnote) private var inlineSize: CGFloat = 20
    @Environment(\.dynamicTypeSize) private var typeSize

    init(name: String, brand: ModelBrand, style: Style = .row) {
        self.name = name
        self.brand = brand
        self.style = style
    }

    init(model: ModelDescriptor, style: Style = .row) {
        self.init(name: model.shortName, brand: ModelBrand.resolve(model), style: style)
    }

    var body: some View {
        HStack(spacing: style == .row ? 12 : 6) {
            ModelLogo(brand: brand, size: size)
            Text(name).font(font).lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        }
    }

    private var size: CGFloat {
        switch style {
        case .row: rowSize
        case .inline: inlineSize
        }
    }

    private var font: Font {
        switch style {
        case .row: .body
        case .inline: .footnote
        }
    }
}
