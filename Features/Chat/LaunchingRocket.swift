import SwiftUI

/// A rocket that goes round a clock dial while a model is not ready yet. Decorative: the words beside it are what
/// VoiceOver reads. Still under Reduce Motion.
struct LaunchingRocket: View {
    @ScaledMetric(relativeTo: .footnote) private var size: CGFloat = 28
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RocketDial(isStill: reduceMotion)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Core Animation and not a SwiftUI timeline: the render server turns the rocket, so the app does no work per frame,
/// and it keeps moving while a model load keeps the processor busy.
private struct RocketDial: UIViewRepresentable {
    let isStill: Bool

    func makeUIView(context: Context) -> RocketDialView { RocketDialView() }

    func updateUIView(_ view: RocketDialView, context: Context) { view.isStill = isStill }
}

private final class RocketDialView: UIView {
    private let dial = CAShapeLayer()
    private let hub = CAShapeLayer()
    /// The rocket and its exhaust, which turn together.
    private let orbit = CALayer()
    private let exhaust = CAShapeLayer()
    private let rocket = CAShapeLayer()
    private static let turn = "turn"

    var isStill = false {
        didSet { if isStill != oldValue { animate() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for shape in [dial, exhaust] {
            shape.fillColor = nil
            shape.lineCap = .round
        }
        rocket.fillRule = .evenOdd
        orbit.addSublayer(exhaust)
        orbit.addSublayer(rocket)
        layer.addSublayer(dial)
        layer.addSublayer(hub)
        layer.addSublayer(orbit)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
            (view: RocketDialView, _: UITraitCollection) in view.colour()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        colour()
        animate()
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        colour()
    }

    /// Paths are made only when the size changes, never per frame.
    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let radius = side * 0.36
        let top = -CGFloat.pi / 2

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for part in [dial, hub, orbit, exhaust, rocket] { part.frame = bounds }
        dial.lineWidth = side * 0.07
        dial.path = UIBezierPath(arcCenter: centre, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: true).cgPath
        hub.path = UIBezierPath(arcCenter: centre, radius: side * 0.05, startAngle: 0, endAngle: 2 * .pi, clockwise: true).cgPath
        exhaust.lineWidth = side * 0.09
        exhaust.path = UIBezierPath(
            arcCenter: centre, radius: radius, startAngle: top - 1.9, endAngle: top - 0.65, clockwise: true).cgPath
        rocket.path = Self.rocketPath(at: CGPoint(x: centre.x, y: centre.y - radius), length: side * 0.46)
        CATransaction.commit()
    }

    /// Nose to the right, which is the way round at the top of the dial.
    private static func rocketPath(at middle: CGPoint, length: CGFloat) -> CGPath {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: middle.x + x * length, y: middle.y + y * length)
        }
        let path = UIBezierPath()
        path.move(to: point(0.5, 0))
        path.addQuadCurve(to: point(-0.15, -0.22), controlPoint: point(0.28, -0.24))
        path.addLine(to: point(-0.34, -0.2))
        path.addLine(to: point(-0.5, -0.34))
        path.addLine(to: point(-0.42, -0.1))
        path.addLine(to: point(-0.42, 0.1))
        path.addLine(to: point(-0.5, 0.34))
        path.addLine(to: point(-0.34, 0.2))
        path.addLine(to: point(-0.15, 0.22))
        path.addQuadCurve(to: point(0.5, 0), controlPoint: point(0.28, 0.24))
        path.close()
        // The window, cut out by the even-odd fill.
        path.append(UIBezierPath(arcCenter: point(0.08, 0), radius: length * 0.09, startAngle: 0, endAngle: 2 * .pi, clockwise: true))
        return path.cgPath
    }

    private func colour() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dial.strokeColor = UIColor.quaternaryLabel.resolvedColor(with: traitCollection).cgColor
        hub.fillColor = UIColor.tertiaryLabel.resolvedColor(with: traitCollection).cgColor
        exhaust.strokeColor = UIColor.systemOrange.resolvedColor(with: traitCollection).cgColor
        rocket.fillColor = tintColor.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }

    private func animate() {
        orbit.removeAnimation(forKey: Self.turn)
        guard !isStill, window != nil else { return }
        let animation = CABasicAnimation(keyPath: "transform.rotation.z")
        animation.fromValue = 0
        animation.toValue = 2 * Double.pi
        animation.duration = 1.6
        animation.repeatCount = .infinity
        // Kept through a trip to the background, which otherwise strips it from the layer.
        animation.isRemovedOnCompletion = false
        orbit.add(animation, forKey: Self.turn)
    }
}
