import UIKit

/// Every cold launch: the icon's ticket draws itself on black and its stub tears off, then the ticket's body opens
/// out as a window and the app rushes through it. Only the curtain is masked, never the app's own views, so its glass bars render untouched.
final class LaunchCurtain: UIView {
    private let backing = UIView()
    private let ticket = Ticket()

    /// Covers the window from the first frame; `play()` runs it once the scene is actually on screen.
    /// Nil with Reduce Motion.
    static func install(in window: UIWindow) -> LaunchCurtain? {
        guard !UIAccessibility.isReduceMotionEnabled else { return nil }
        let curtain = LaunchCurtain()
        window.addSubview(curtain)
        curtain.pin(to: window)
        return curtain
    }

    private init() {
        super.init(frame: .zero)
        accessibilityElementsHidden = true
        backing.backgroundColor = Theme.bg // the launch screen's black, so the cut from it is invisible
        addSubview(backing)
        backing.pin(to: self)
        addSubview(ticket)
        ticket.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            ticket.centerXAnchor.constraint(equalTo: centerXAnchor),
            ticket.centerYAnchor.constraint(equalTo: centerYAnchor),
            ticket.widthAnchor.constraint(equalToConstant: 220),
            ticket.heightAnchor.constraint(equalTo: ticket.widthAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    /// About two seconds, then the curtain removes itself.
    func play() {
        Task {
            layoutIfNeeded()
            // A beat of black first, so launch work can't swallow the start of the draw.
            try? await Task.sleep(for: .seconds(0.15))
            ticket.drawOn(duration: 0.55)
            try? await Task.sleep(for: .seconds(0.6))
            ticket.land()
            try? await Task.sleep(for: .seconds(0.3))
            Haptics.thunk()
            ticket.tear()
            try? await Task.sleep(for: .seconds(0.3))
            let reveal = open()
            try? await Task.sleep(for: .seconds(reveal))
            removeFromSuperview()
        }
    }

    /// Cuts the ticket body's outline out of the black, laid over the drawn line, and grows it past the corners.
    private func open() -> TimeInterval {
        layoutIfNeeded()
        let u = ticket.bounds.width / 100
        let hole = CAShapeLayer()
        hole.bounds = ticket.bounds
        hole.position = ticket.center
        let path = CGMutablePath()
        path.addRect(ticket.bounds.insetBy(dx: -4000, dy: -4000)) // stays black everywhere but the hole
        path.addPath(Ticket.body(unit: u))
        hole.path = path
        hole.fillRule = .evenOdd
        // Big enough that the body's short side clears the window's corners.
        let scale = 1.3 * hypot(bounds.width, bounds.height) / (38 * u)
        let start = CATransform3DMakeAffineTransform(Ticket.tilt)
        let end = CATransform3DScale(start, scale, scale, 1)
        hole.transform = end
        backing.layer.mask = hole
        let grow = CABasicAnimation(keyPath: "transform")
        grow.fromValue = start
        grow.toValue = end
        grow.duration = 0.7
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.6, 0, 0.9, 0.35) // eases out of the ticket, then rushes
        hole.add(grow, forKey: "grow")
        isUserInteractionEnabled = false
        ticket.vanish()
        return grow.duration
    }
}
