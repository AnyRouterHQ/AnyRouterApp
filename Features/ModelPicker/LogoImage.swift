import UIKit

/// A logo asset drawn at the size it is shown. A picker or a menu keeps only the image and the text of a label and drops
/// their frames, so a vector logo at its own size (the brand mark is hundreds of points wide) filled the whole Decisions
/// sheet. Drawn at the slot's size, the image fits the slot wherever it lands.
@MainActor
enum LogoImage {
    private static var cache: [String: UIImage] = [:]
    private static var marks: [URL: Task<SVGMark?, Never>] = [:]

    static func make(_ name: String, side: CGFloat, template: Bool) -> UIImage? {
        let key = "\(name)|\(Int((side * 4).rounded()))|\(template)"
        if let hit = cache[key] { return hit }
        guard let source = UIImage(named: name), source.size.width > 0, source.size.height > 0 else { return nil }
        let scale = side / max(source.size.width, source.size.height)
        let size = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let drawn = UIGraphicsImageRenderer(size: size).image { _ in source.draw(in: CGRect(origin: .zero, size: size)) }
        let image = drawn.withRenderingMode(template ? .alwaysTemplate : .alwaysOriginal)
        cache[key] = image
        return image
    }

    /// A catalog logo that `load` has drawn, so a row that scrolls back shows it in its first frame.
    static func drawn(_ url: URL, side: CGFloat) -> UIImage? { cache[key(url, side)] }

    /// A catalog logo at `side`. Each is fetched and read once, whatever sizes it is shown at; one that did not load is
    /// asked for again the next time it is shown.
    static func load(_ url: URL, side: CGFloat, session: URLSession = .shared) async -> UIImage? {
        if let hit = drawn(url, side: side) { return hit }
        let mark = marks[url] ?? Task.detached { () -> SVGMark? in
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return SVGMark(data)
        }
        marks[url] = mark
        guard let image = await mark.value?.image(side: side) else {
            marks[url] = nil
            return nil
        }
        cache[key(url, side)] = image
        return image
    }

    private static func key(_ url: URL, _ side: CGFloat) -> String { "\(url.absoluteString)|\(Int((side * 4).rounded()))" }
}
