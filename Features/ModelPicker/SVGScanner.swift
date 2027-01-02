import SwiftUI

/// Reads the number lists, transforms and path data of an SVG attribute. Each returns nil on text it does not know.
struct SVGScanner {
    private let bytes: [UInt8]
    private var at = 0

    private init(_ text: some StringProtocol) { bytes = Array(text.utf8) }

    static func numbers(_ text: some StringProtocol) -> [CGFloat]? {
        var scanner = SVGScanner(text)
        var list: [CGFloat] = []
        while scanner.hasMore {
            guard let number = scanner.number() else { return nil }
            list.append(number)
        }
        return list
    }

    /// `translate(8 8) scale(2)`: the last one applies first.
    static func transform(_ text: String) -> CGAffineTransform? {
        var result = CGAffineTransform.identity
        for call in text.split(separator: ")") where !call.allSatisfy(\.isWhitespace) {
            let parts = call.split(separator: "(")
            guard parts.count == 2, let v = numbers(parts[1]) else { return nil }
            let step: CGAffineTransform
            switch (parts[0].trimmingCharacters(in: CharacterSet(charactersIn: " ,\n\t")), v.count) {
            case ("matrix", 6): step = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
            case ("translate", 1): step = CGAffineTransform(translationX: v[0], y: 0)
            case ("translate", 2): step = CGAffineTransform(translationX: v[0], y: v[1])
            case ("scale", 1): step = CGAffineTransform(scaleX: v[0], y: v[0])
            case ("scale", 2): step = CGAffineTransform(scaleX: v[0], y: v[1])
            case ("rotate", 1): step = CGAffineTransform(rotationAngle: v[0] * .pi / 180)
            case ("rotate", 3):
                step = CGAffineTransform(translationX: v[1], y: v[2]).rotated(by: v[0] * .pi / 180).translatedBy(x: -v[1], y: -v[2])
            default: return nil
            }
            result = step.concatenating(result)
        }
        return result
    }

    static func path(_ text: String) -> Path? {
        var scanner = SVGScanner(text)
        var path = Path()
        var pen = CGPoint.zero
        var start = CGPoint.zero
        // The last control point, which `S` and `T` mirror when the command before them was of the same kind.
        var cubic: CGPoint?
        var quad: CGPoint?
        while scanner.hasMore {
            guard var verb = scanner.letter() else { return nil }
            repeat {
                let base = verb.isLowercase ? pen : .zero
                var nextCubic: CGPoint?
                var nextQuad: CGPoint?
                switch verb.uppercased() {
                case "M":
                    guard let to = scanner.point(from: base) else { return nil }
                    path.move(to: to)
                    (pen, start) = (to, to)
                    // More points after a move are lines.
                    verb = verb == "m" ? "l" : "L"
                case "L":
                    guard let to = scanner.point(from: base) else { return nil }
                    path.addLine(to: to)
                    pen = to
                case "H":
                    guard let x = scanner.number() else { return nil }
                    pen.x = base.x + x
                    path.addLine(to: pen)
                case "V":
                    guard let y = scanner.number() else { return nil }
                    pen.y = base.y + y
                    path.addLine(to: pen)
                case "C", "S":
                    let first = verb.uppercased() == "C" ? scanner.point(from: base) : pen.mirrored(cubic)
                    guard let first, let second = scanner.point(from: base), let to = scanner.point(from: base) else { return nil }
                    path.addCurve(to: to, control1: first, control2: second)
                    (pen, nextCubic) = (to, second)
                case "Q", "T":
                    let control = verb.uppercased() == "Q" ? scanner.point(from: base) : pen.mirrored(quad)
                    guard let control, let to = scanner.point(from: base) else { return nil }
                    path.addQuadCurve(to: to, control: control)
                    (pen, nextQuad) = (to, control)
                case "A":
                    guard let rx = scanner.number(), let ry = scanner.number(), let turn = scanner.number(),
                          let large = scanner.flag(), let sweep = scanner.flag(), let to = scanner.point(from: base) else { return nil }
                    path.addArc(from: pen, to: to, radii: CGSize(width: abs(rx), height: abs(ry)), turn: turn * .pi / 180,
                                large: large, sweep: sweep)
                    pen = to
                case "Z":
                    path.closeSubpath()
                    pen = start
                default: return nil
                }
                (cubic, quad) = (nextCubic, nextQuad)
            } while verb.uppercased() != "Z" && scanner.isAtNumber
        }
        return path
    }

    private var hasMore: Bool {
        mutating get {
            while at < bytes.count, [0x20, 0x09, 0x0A, 0x0D, 0x2C].contains(bytes[at]) { at += 1 }
            return at < bytes.count
        }
    }

    private var isAtNumber: Bool {
        mutating get { hasMore && !isLetter }
    }

    private var isLetter: Bool { Character(UnicodeScalar(bytes[at])).isLetter }

    private mutating func letter() -> Character? {
        guard isLetter else { return nil }
        defer { at += 1 }
        return Character(UnicodeScalar(bytes[at]))
    }

    /// Path data packs numbers: `1.5.5-2` is 1.5, 0.5 and -2.
    private mutating func number() -> CGFloat? {
        guard hasMore else { return nil }
        let start = at
        skip("+-")
        digits()
        if skip(".") { digits() }
        if skip("eE") {
            skip("+-")
            digits()
        }
        return Double(String(decoding: bytes[start..<at], as: UTF8.self)).map { CGFloat($0) }
    }

    /// An arc's flag is one digit, and the next number may follow it at once: `a1 1 0 01.5.5`.
    private mutating func flag() -> Bool? {
        guard hasMore else { return nil }
        if skip("0") { return false }
        return skip("1") ? true : nil
    }

    private mutating func point(from base: CGPoint) -> CGPoint? {
        guard let x = number(), let y = number() else { return nil }
        return CGPoint(x: base.x + x, y: base.y + y)
    }

    private mutating func digits() {
        while at < bytes.count, (0x30...0x39).contains(bytes[at]) { at += 1 }
    }

    @discardableResult
    private mutating func skip(_ any: String) -> Bool {
        guard at < bytes.count, any.utf8.contains(bytes[at]) else { return false }
        at += 1
        return true
    }
}

private extension CGPoint {
    /// `control` on the other side of this point, or this point when there is none.
    func mirrored(_ control: CGPoint?) -> CGPoint {
        guard let control else { return self }
        return CGPoint(x: 2 * x - control.x, y: 2 * y - control.y)
    }
}

private extension Path {
    /// An SVG arc names its ends and radii. Seen from the unit circle that the radii and the turn map to the ellipse, it
    /// is a plain arc between two points.
    mutating func addArc(from: CGPoint, to: CGPoint, radii: CGSize, turn: CGFloat, large: Bool, sweep: Bool) {
        guard from != to else { return }
        guard radii.width > 0, radii.height > 0 else { return addLine(to: to) }
        var ellipse = CGAffineTransform(rotationAngle: turn).scaledBy(x: radii.width, y: radii.height)
        let reach = from.applying(ellipse.inverted()).distance(to: to.applying(ellipse.inverted()))
        // Radii too short to reach both ends grow until they do.
        if reach > 2 { ellipse = ellipse.scaledBy(x: reach / 2, y: reach / 2) }
        let a = from.applying(ellipse.inverted())
        let b = to.applying(ellipse.inverted())
        let gap = a.distance(to: b)
        let side = max(0, 1 / (gap * gap) - 0.25).squareRoot() * (large == sweep ? -1 : 1)
        let center = CGPoint(x: (a.x + b.x) / 2 - side * (b.y - a.y), y: (a.y + b.y) / 2 + side * (b.x - a.x))
        let first = atan2(a.y - center.y, a.x - center.x)
        var delta = atan2(b.y - center.y, b.x - center.x) - first
        if sweep, delta < 0 { delta += 2 * .pi }
        if !sweep, delta > 0 { delta -= 2 * .pi }
        addRelativeArc(center: center, radius: 1, startAngle: .radians(first), delta: .radians(delta), transform: ellipse)
    }
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat { hypot(other.x - x, other.y - y) }
}
