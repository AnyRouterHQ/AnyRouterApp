import SwiftUI

/// The lines of a face, in the square of 100 by 100 of `AvatarParts`.
enum AvatarDrawing {
    static let side: CGFloat = 100

    /// Read once: a list draws them many times.
    private static let outlines = Dictionary(uniqueKeysWithValues: AvatarBody.allCases.map { ($0, Path($0.outline) ?? Path()) })

    static func outline(_ body: AvatarBody) -> Path { outlines[body] ?? Path() }

    /// Both eyes, always as filled areas.
    static func eyes(_ kind: AvatarEyes, in body: AvatarBody, mood: BotMood) -> Path {
        let place = body.eyePlace, scale = place.scale, size = kind.size
        let pen = StrokeStyle(lineWidth: 5.4 * scale, lineCap: .round)

        func both(_ eye: (CGFloat, CGFloat) -> Path) -> Path {
            var path = eye(place.x - place.apart, -1)
            path.addPath(eye(place.x + place.apart, 1))
            return path
        }
        func upright(x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 1, turn: CGFloat = 0) -> Path {
            both { middle, direction in
                bar(x: 0, y: 0, halfWidth: size.halfWidth * scale, height: size.height * scale * height, corner: size.corner * scale)
                    .applying(CGAffineTransform(rotationAngle: -direction * turn * .pi / 180))
                    .applying(CGAffineTransform(translationX: middle + x, y: place.y + y))
            }
        }

        switch mood {
        case .idle: return upright()
        case .thinking: return upright(x: 5, y: -6, height: 0.8)
        case .working: return upright(y: 6, height: 0.55)
        case .talking: return upright(y: -5, height: 0.85)
        case .needsYou: return upright(y: -3, height: 1.18)
        case .problem: return upright(height: 0.95, turn: 24)
        case .listening:
            return both { x, _ in bar(x: x, y: place.y, halfWidth: 7.6 * scale, height: 15.2 * scale, corner: 7.6 * scale) }
        case .done:
            return both { x, _ in
                Path { path in
                    path.move(to: CGPoint(x: x - 7 * scale, y: place.y + 3))
                    path.addQuadCurve(
                        to: CGPoint(x: x + 7 * scale, y: place.y + 3), control: CGPoint(x: x, y: place.y - 9 * scale))
                }.strokedPath(pen)
            }
        case .asleep:
            return both { x, _ in
                Path { path in
                    path.move(to: CGPoint(x: x - 6.5 * scale, y: place.y + 3))
                    path.addLine(to: CGPoint(x: x + 6.5 * scale, y: place.y + 3))
                }.strokedPath(pen)
            }
        }
    }

    static func mouthMiddle(in body: AvatarBody) -> CGPoint {
        CGPoint(x: body.eyePlace.x, y: body.eyePlace.y + 14 * body.eyePlace.scale + 1)
    }

    /// Three bars, only while the bot answers.
    static func mouth(in body: AvatarBody) -> Path {
        let middle = mouthMiddle(in: body), scale = body.eyePlace.scale
        let bars: [(CGFloat, CGFloat)] = [(-1, 6), (0, 13), (1, 8)]
        return bars.reduce(into: Path()) { path, part in
            path.addPath(bar(
                x: middle.x + part.0 * 8 * scale, y: middle.y, halfWidth: 2.2 * scale, height: part.1 * scale, corner: 2.2 * scale))
        }
    }

    private static func bar(x: CGFloat, y: CGFloat, halfWidth: CGFloat, height: CGFloat, corner: CGFloat) -> Path {
        let radius = min(corner, halfWidth, height / 2)
        return Path(
            roundedRect: CGRect(x: x - halfWidth, y: y - height / 2, width: 2 * halfWidth, height: height),
            cornerSize: CGSize(width: radius, height: radius), style: .circular)
    }
}
