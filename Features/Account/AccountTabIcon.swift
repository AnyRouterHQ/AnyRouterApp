import UIKit

/// The drawing behind `AccountTabIconLogic`. A tab bar takes a finished image, so a view such as `AsyncImage` does not work there.
@MainActor
enum AccountTabIcon {
    /// Nothing of the account's picture stays on the device after a sign-out, so it is read without the shared web cache.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    private static let rect = CGRect(x: 0, y: 0, width: 26, height: 26)

    /// A disc with the letters cut out. The tab bar tints it like a symbol, in light, dark and selected.
    static func initials(_ text: String) -> UIImage {
        UIGraphicsImageRenderer(bounds: rect).image { context in
            UIColor.black.setFill()
            UIBezierPath(ovalIn: rect).fill()
            context.cgContext.setBlendMode(.destinationOut)
            let words = NSAttributedString(string: text, attributes: [
                .font: UIFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: UIColor.black,
            ])
            let size = words.size()
            words.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
        }
        .withRenderingMode(.alwaysTemplate)
    }

    /// The account's picture as it is, nil when it cannot be read.
    static func photo(_ url: URL) async -> UIImage? {
        guard let (data, _) = try? await session.data(from: url) else { return nil }
        return UIImage(data: data)
    }

    /// The picture in a circle.
    static func picture(_ url: URL) async -> UIImage? {
        guard let photo = await Self.photo(url), photo.size.width > 0, photo.size.height > 0 else { return nil }
        let scale = max(rect.width / photo.size.width, rect.height / photo.size.height)
        let size = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
        return UIGraphicsImageRenderer(bounds: rect).image { _ in
            UIBezierPath(ovalIn: rect).addClip()
            photo.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
        }
        .withRenderingMode(.alwaysOriginal)
    }
}
