import SwiftUI

/// A logo from the catalog. iOS reads an SVG only from an asset catalog, so this reads the part of SVG that logos use:
/// paths, circles, ellipses and rectangles with plain fills and strokes. A file with anything else (text, pictures,
/// gradients) gives nil, so the caller keeps its fallback and never shows half a logo.
struct SVGMark: Sendable {
    enum Paint: Equatable, Sendable {
        /// `currentColor`, and black, which is what SVG draws without a color: the ink of a single-color mark.
        case ink
        case rgb(UInt32)
    }

    struct Shape: Sendable {
        var path: Path
        var style: Style
    }

    struct Style: Sendable {
        var fill: Paint? = .ink
        var stroke: Paint?
        var lineWidth: CGFloat = 1
        var cap = CGLineCap.butt
        var join = CGLineJoin.miter
        var opacity: CGFloat = 1
        var evenOdd = false
        var transform = CGAffineTransform.identity
    }

    let box: CGRect
    let shapes: [Shape]

    /// True when the mark takes the text color, as the bundled single-color marks do.
    var isTemplate: Bool { shapes.allSatisfy { $0.style.fill ?? .ink == .ink && $0.style.stroke ?? .ink == .ink } }

    init?(_ data: Data) {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse(), let box = reader.box, box.width > 0, box.height > 0, !reader.shapes.isEmpty else { return nil }
        self.box = box
        shapes = reader.shapes
    }

    func image(side: CGFloat) -> UIImage {
        let scale = side / max(box.width, box.height)
        let size = CGSize(width: box.width * scale, height: box.height * scale)
        let drawn = UIGraphicsImageRenderer(size: size).image { renderer in
            let context = renderer.cgContext
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -box.minX, y: -box.minY)
            for shape in shapes { shape.draw(in: context) }
        }
        return drawn.withRenderingMode(isTemplate ? .alwaysTemplate : .alwaysOriginal)
    }
}

extension SVGMark.Paint {
    var color: CGColor {
        guard case .rgb(let value) = self else { return UIColor.black.cgColor }
        let part = { (shift: UInt32) in CGFloat(value >> shift & 0xFF) / 255 }
        return UIColor(red: part(16), green: part(8), blue: part(0), alpha: 1).cgColor
    }
}

extension SVGMark.Shape {
    func draw(in context: CGContext) {
        context.saveGState()
        context.concatenate(style.transform)
        context.setAlpha(style.opacity)
        if let fill = style.fill {
            context.addPath(path.cgPath)
            context.setFillColor(fill.color)
            context.fillPath(using: style.evenOdd ? .evenOdd : .winding)
        }
        if let stroke = style.stroke {
            context.addPath(path.cgPath)
            context.setStrokeColor(stroke.color)
            context.setLineWidth(style.lineWidth)
            context.setLineCap(style.cap)
            context.setLineJoin(style.join)
            context.strokePath()
        }
        context.restoreGState()
    }
}

/// Walks the file. An element takes its parent's style and changes what its own attributes say.
private final class Reader: NSObject, XMLParserDelegate {
    var box: CGRect?
    var shapes: [SVGMark.Shape] = []
    private var styles = [SVGMark.Style()]

    func parser(
        _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        var values = attributes
        for rule in (attributes["style"] ?? "").split(separator: ";") {
            let parts = rule.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 { values[parts[0]] = parts[1] }
        }
        guard let style = styles[styles.count - 1].applying(values) else { return parser.abortParsing() }
        styles.append(style)
        let number = { (key: String) in values[key].flatMap(Double.init).map { CGFloat($0) } ?? 0 }
        var path: Path?
        switch name {
        case "g", "title", "desc": return
        case "svg":
            if let view = values["viewBox"].flatMap({ SVGScanner.numbers($0) }), view.count == 4 {
                box = CGRect(x: view[0], y: view[1], width: view[2], height: view[3])
            }
            return
        case "path":
            path = values["d"].flatMap { SVGScanner.path($0) }
        case "circle":
            path = Self.ellipse(number("cx"), number("cy"), number("r"), number("r"))
        case "ellipse":
            path = Self.ellipse(number("cx"), number("cy"), number("rx"), number("ry"))
        case "rect":
            let rect = CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
            let corner = CGSize(width: min(number(values["rx"] == nil ? "ry" : "rx"), rect.width / 2),
                                height: min(number(values["ry"] == nil ? "rx" : "ry"), rect.height / 2))
            path = Path(roundedRect: rect, cornerSize: corner, style: .circular)
        default: break
        }
        guard let path else { return parser.abortParsing() }
        shapes.append(SVGMark.Shape(path: path, style: style))
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        styles.removeLast()
    }

    private static func ellipse(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    }
}

private extension SVGMark.Style {
    /// Nil when a paint or a transform is of a kind this does not read.
    func applying(_ values: [String: String]) -> SVGMark.Style? {
        var style = self
        if let fill = values["fill"] {
            guard let paint = Self.paint(fill) else { return nil }
            style.fill = paint.value
        }
        if let stroke = values["stroke"] {
            guard let paint = Self.paint(stroke) else { return nil }
            style.stroke = paint.value
        }
        if let width = values["stroke-width"].flatMap(Double.init) { style.lineWidth = width }
        if let cap = values["stroke-linecap"] { style.cap = cap == "round" ? .round : cap == "square" ? .square : .butt }
        if let join = values["stroke-linejoin"] { style.join = join == "round" ? .round : join == "bevel" ? .bevel : .miter }
        if let opacity = values["opacity"].flatMap(Double.init) { style.opacity *= opacity }
        if let rule = values["fill-rule"] { style.evenOdd = rule == "evenodd" }
        if let list = values["transform"] {
            guard let transform = SVGScanner.transform(list) else { return nil }
            style.transform = transform.concatenating(style.transform)
        }
        return style
    }

    private struct Read { let value: SVGMark.Paint? }

    private static func paint(_ text: String) -> Read? {
        switch text {
        case "none": return Read(value: nil)
        case "currentColor", "black": return Read(value: .ink)
        case "white": return Read(value: .rgb(0xFFFFFF))
        default: break
        }
        guard text.hasPrefix("#") else { return nil }
        let digits = text.dropFirst()
        let full = digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : String(digits)
        guard full.count == 6, let value = UInt32(full, radix: 16) else { return nil }
        return Read(value: value == 0 ? .ink : .rgb(value))
    }
}
