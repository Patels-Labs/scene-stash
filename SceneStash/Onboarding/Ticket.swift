import UIKit

/// The app icon's torn ticket, drawn live: one amber line, perforation dots, and a solid stub. Same 100-unit grid and
/// paths as Design/icons.py, so every frame of the animations can end on exactly the icon.
/// It starts undrawn; `drawOn`, `land` and `tear` bring it to the icon's pose, and `vanish` clears it away.
final class Ticket: UIView {
    static let tilt = CGAffineTransform(rotationAngle: -8 * .pi / 180)

    private let line = CAShapeLayer()
    private let dots = CAShapeLayer()
    private let stub = UIView()
    private let stubShape = CAShapeLayer()

    init() {
        super.init(frame: .zero)
        accessibilityElementsHidden = true
        transform = Self.tilt
        for shape in [line, dots, stubShape] {
            shape.fillColor = nil
            shape.strokeColor = Theme.accent.cgColor
            shape.lineCap = .round
            shape.lineJoin = .round
        }
        stubShape.fillColor = Theme.accent.withAlphaComponent(0).cgColor // fades in from clear amber, not from nothing
        line.strokeEnd = 0
        dots.opacity = 0
        stubShape.strokeEnd = 0
        layer.addSublayer(line)
        layer.addSublayer(dots)
        stub.layer.addSublayer(stubShape)
        addSubview(stub)
        stub.layer.anchorPoint = CGPoint(x: 0.67, y: 0.69) // the stub tips about its bottom-left corner, as in the icon
    }
    required init?(coder: NSCoder) { fatalError() }

    /// The middle of the body, on the grid: the window opens around this point.
    static let bodyCentre = CGPoint(x: 39.5, y: 50)

    /// The body as a closed shape, in this view's coordinates: the window the launch animation opens into the app.
    static func body(unit u: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addPath(outline(unit: u))
        path.closeSubpath()
        return path
    }

    private static func outline(unit u: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 61 * u, y: 31 * u))
        p.addLine(to: CGPoint(x: 25 * u, y: 31 * u))
        p.addQuadCurve(to: CGPoint(x: 18 * u, y: 38 * u), control: CGPoint(x: 18 * u, y: 31 * u))
        p.addLine(to: CGPoint(x: 18 * u, y: 62 * u))
        p.addQuadCurve(to: CGPoint(x: 25 * u, y: 69 * u), control: CGPoint(x: 18 * u, y: 69 * u))
        p.addLine(to: CGPoint(x: 61 * u, y: 69 * u))
        return p
    }

    private var torn: CGAffineTransform {
        let u = bounds.width / 100
        return CGAffineTransform(rotationAngle: 13 * .pi / 180).concatenating(CGAffineTransform(translationX: 3 * u, y: 5 * u))
    }

    /// The outline draws itself, body first from the top edge, then the stub's outline.
    func drawOn(duration: TimeInterval) {
        stroke(line, delay: 0, duration: duration * 0.75)
        stroke(stubShape, delay: duration * 0.6, duration: duration * 0.4)
    }

    /// The perforation appears and the stub fills in solid with a small pop: now it's the icon, untorn.
    func land() {
        animate(dots, "opacity", to: 1, duration: 0.15)
        animate(stubShape, "fillColor", to: Theme.accent.cgColor, duration: 0.16)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        stub.transform = CGAffineTransform(scaleX: 1.1, y: 1.1)
        Spring.move(response: 0.35, bounce: 0.5) { self.stub.transform = .identity }
    }

    /// Snaps the stub away to where it sits in the icon: dropped and tipped.
    func tear() {
        Spring.move(response: 0.5, bounce: 0.45) { self.stub.transform = self.torn }
    }

    /// The line and dots fade while the stub falls away.
    func vanish() {
        animate(line, "opacity", to: 0, duration: 0.2)
        animate(dots, "opacity", to: 0, duration: 0.15)
        let drop = torn.concatenating(CGAffineTransform(translationX: 0, y: bounds.height * 0.3))
        UIView.animate(withDuration: 0.5, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
            self.stub.transform = drop.rotated(by: 0.3)
        }
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) { self.stub.alpha = 0 }
    }

    private func stroke(_ shape: CAShapeLayer, delay: TimeInterval, duration: TimeInterval) {
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.duration = duration
        draw.beginTime = CACurrentMediaTime() + delay
        draw.fillMode = .backwards
        draw.timingFunction = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.25, 1)
        // Model value and animation in one transaction: committing the model first flashes the finished line for a frame.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.strokeEnd = 1
        shape.add(draw, forKey: "draw")
        CATransaction.commit()
    }

    private func animate(_ shape: CAShapeLayer, _ keyPath: String, to value: Any, duration: TimeInterval) {
        let change = CABasicAnimation(keyPath: keyPath)
        change.fromValue = shape.value(forKeyPath: keyPath)
        change.toValue = value
        change.duration = duration
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.setValue(value, forKeyPath: keyPath)
        shape.add(change, forKey: keyPath)
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let u = bounds.width / 100
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shape in [line, dots] { shape.frame = bounds; shape.lineWidth = 3.8 * u }
        line.path = Self.outline(unit: u)
        let perforation = CGMutablePath()
        perforation.move(to: CGPoint(x: 61 * u, y: 31 * u))
        perforation.addLine(to: CGPoint(x: 61 * u, y: 69 * u))
        dots.path = perforation
        dots.lineDashPattern = [0, NSNumber(value: Double(6.33 * u))] // zero-length dashes with round caps: dots
        stub.bounds = bounds
        stub.center = CGPoint(x: 67 * u, y: 69 * u)
        stubShape.frame = stub.bounds
        stubShape.lineWidth = 3.8 * u
        // Square where it tore from the body, rounded on the outside.
        let stubPath = CGMutablePath()
        stubPath.move(to: CGPoint(x: 67 * u, y: 31 * u))
        stubPath.addLine(to: CGPoint(x: 76 * u, y: 31 * u))
        stubPath.addQuadCurve(to: CGPoint(x: 82 * u, y: 37 * u), control: CGPoint(x: 82 * u, y: 31 * u))
        stubPath.addLine(to: CGPoint(x: 82 * u, y: 63 * u))
        stubPath.addQuadCurve(to: CGPoint(x: 76 * u, y: 69 * u), control: CGPoint(x: 82 * u, y: 69 * u))
        stubPath.addLine(to: CGPoint(x: 67 * u, y: 69 * u))
        stubPath.closeSubpath()
        stubShape.path = stubPath
        CATransaction.commit()
    }
}
