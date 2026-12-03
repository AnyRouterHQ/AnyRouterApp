import CoreGraphics
import Foundation

enum ImageZoom {
    static let minimumScale: CGFloat = 1
    static let maximumScale: CGFloat = 5
    static let doubleTapScale: CGFloat = 2.5
    static let dismissDistance: CGFloat = 90

    static func doubleTapTarget(current: CGFloat) -> CGFloat {
        current > minimumScale + 0.01 ? minimumScale : doubleTapScale
    }

    static func zoomRect(center: CGPoint, scale: CGFloat, size: CGSize) -> CGRect {
        let width = size.width / scale
        let height = size.height / scale
        return CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    }

    static func shouldDismiss(pull: CGFloat, scale: CGFloat) -> Bool {
        scale <= minimumScale + 0.01 && abs(pull) >= dismissDistance
    }

    static func backdropOpacity(pull: CGFloat) -> Double {
        max(0.3, 1 - Double(abs(pull)) / 400)
    }
}
