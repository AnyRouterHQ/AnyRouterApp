import UIKit

/// The drawing behind `AccountTabIconLogic`. A tab bar takes a finished image, so a view such as `AsyncImage` does not work there.
@MainActor
enum AccountTabIcon {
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

    /// The picture in a circle, nil when it cannot be read. The system's web cache keeps it for the next launch.
    static func picture(_ url: URL) async -> UIImage? {
        let request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad)
        guard let (data, _) = try? await URLSession.shared.data(for: request), let photo = UIImage(data: data),
              photo.size.width > 0, photo.size.height > 0 else { return nil }
        let scale = max(rect.width / photo.size.width, rect.height / photo.size.height)
        let size = CGSize(width: photo.size.width * scale, height: photo.size.height * scale)
        return UIGraphicsImageRenderer(bounds: rect).image { _ in
            UIBezierPath(ovalIn: rect).addClip()
            photo.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
        }
        .withRenderingMode(.alwaysOriginal)
    }
}
