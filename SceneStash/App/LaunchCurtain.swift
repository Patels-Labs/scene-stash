import UIKit

/// Every cold launch: the icon's ticket draws itself on black and its stub tears off, then the ticket's body opens
/// out as a window and the app rushes through it. Only the curtain is masked, never the app's own views, so its glass bars render untouched.
final class LaunchCurtain: UIView {
    private let backing = UIView()
    private let ticket = Ticket()
    /// "A Patel's Labs App", one label per letter so each can rise in on its own.
    private let byline = UIStackView()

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

        let font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: UIFont(
            descriptor: UIFont.systemFont(ofSize: 14, weight: .semibold).fontDescriptor.withDesign(.rounded)!, size: 14))
        let lab = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: UIFont(
            descriptor: UIFont.systemFont(ofSize: 14, weight: .heavy).fontDescriptor.withDesign(.rounded)!, size: 14))
        for (text, isLab) in [("A ", false), ("Patel's Labs", true), (" App", false)] {
            for ch in text {
                let letter = UILabel.make(isLab ? lab : font, isLab ? Theme.accent : UIColor(white: 1, alpha: 0.72))
                letter.text = String(ch)
                letter.alpha = 0
                letter.transform = CGAffineTransform(translationX: 0, y: 7)
                byline.addArrangedSubview(letter)
            }
        }
        byline.alignment = .lastBaseline
        addSubview(byline)
        byline.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            byline.centerXAnchor.constraint(equalTo: centerXAnchor),
            byline.topAnchor.constraint(equalTo: ticket.centerYAnchor, constant: 72), // just under the ticket's body
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    /// About 3.3 seconds, then the curtain removes itself.
    func play() {
        Task {
            layoutIfNeeded()
            // A beat of black first, so launch work can't swallow the start of the draw.
            try? await Task.sleep(for: .seconds(0.2))
            ticket.drawOn(duration: 0.85)
            // The byline rises in letter by letter while the stub draws, and is whole well before the tear.
            for (i, letter) in byline.arrangedSubviews.enumerated() {
                UIView.animate(withDuration: 0.32, delay: 0.6 + Double(i) * 0.022, options: .curveEaseOut) {
                    letter.alpha = 1
                    letter.transform = .identity
                }
            }
            try? await Task.sleep(for: .seconds(0.9))
            ticket.land()
            try? await Task.sleep(for: .seconds(0.625))
            Haptics.thunk()
            ticket.tear()
            try? await Task.sleep(for: .seconds(0.625))
            let reveal = open()
            try? await Task.sleep(for: .seconds(reveal))
            removeFromSuperview()
        }
    }

    /// Cuts the ticket body's outline out of the black, laid over the drawn line, and grows it past the corners,
    /// straightening as it goes so it opens evenly instead of sweeping across the screen at an angle.
    private func open() -> TimeInterval {
        layoutIfNeeded()
        let u = ticket.bounds.width / 100
        let hole = CAShapeLayer()
        hole.bounds = ticket.bounds
        // Grow around the body's own middle, not the whole ticket's, or the window drifts sideways as it opens.
        let centre = CGPoint(x: Ticket.bodyCentre.x * u, y: Ticket.bodyCentre.y * u)
        hole.anchorPoint = CGPoint(x: Ticket.bodyCentre.x / 100, y: Ticket.bodyCentre.y / 100)
        hole.position = ticket.convert(centre, to: self)
        let path = CGMutablePath()
        path.addRect(ticket.bounds.insetBy(dx: -4000, dy: -4000)) // stays black everywhere but the hole
        path.addPath(Ticket.body(unit: u))
        hole.path = path
        hole.fillRule = .evenOdd
        // Big enough that the body's short side clears the window's corners.
        let scale = 1.3 * hypot(bounds.width, bounds.height) / (38 * u)
        let start = CATransform3DMakeAffineTransform(Ticket.tilt)
        let end = CATransform3DMakeScale(scale, scale, 1)
        hole.transform = end
        backing.layer.mask = hole
        let grow = CABasicAnimation(keyPath: "transform")
        grow.fromValue = start
        grow.toValue = end
        grow.duration = 0.9
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.65, 0, 0.35, 1) // eases out of the ticket and into the app
        hole.add(grow, forKey: "grow")
        isUserInteractionEnabled = false
        ticket.vanish()
        UIView.animate(withDuration: 0.2) { self.byline.alpha = 0 }
        return grow.duration
    }
}
