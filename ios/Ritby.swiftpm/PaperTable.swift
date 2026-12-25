import SwiftUI
import UIKit

// A paper is brought closer with two fingers, or with two taps, and then has the whole page. There it stays: one finger moves it
// about, and two taps or two fingers put it back in its place. The system's own scrolling does it, so that it follows the finger
// and glides on as everything else on the phone.

/// One for each page that has papers on it.
@Observable
final class PaperTable {
    /// The paper that is held up. The one in its place is not seen meanwhile.
    fileprivate(set) var held: AnyHashable?
    /// It is on its way up or there, and words round it would lie on it.
    fileprivate(set) var isClose = false
    @ObservationIgnored fileprivate weak var hand: Hand?

    func putBack() { hand?.putBack() }
}

extension View {
    /// On a paper in its place. Without its large picture it cannot be brought closer.
    func canComeCloser<ID: Hashable>(_ id: ID, picture: UIImage?, on table: PaperTable) -> some View {
        modifier(CanComeCloser(id: AnyHashable(id), picture: picture, table: table))
    }

    /// On the page, over its papers and under its buttons.
    func holdsPapers(_ table: PaperTable) -> some View { modifier(HoldsPapers(table: table)) }
}

private struct CanComeCloser: ViewModifier {
    let id: AnyHashable
    let picture: UIImage?
    let table: PaperTable

    func body(content: Content) -> some View {
        content
            .opacity(table.held == id ? 0 : 1)
            .overlay { if let picture { Grip(id: id, picture: picture, table: table).accessibilityHidden(true) } }
            .accessibilityZoomAction { zoom in
                guard zoom.direction == .zoomIn else { return table.putBack() }
                if let picture { table.hand?.take(id, picture) }
            }
            // A better picture than the one that was taken hold of.
            .onChange(of: picture) { if let picture, table.held == id { table.hand?.change(to: picture) } }
    }
}

private struct HoldsPapers: ViewModifier {
    let table: PaperTable
    /// The darkest of the table that every page lies on.
    private static let dark = Color(red: 0.075, green: 0.078, blue: 0.082)

    func body(content: Content) -> some View {
        content
            .overlay { Hands(table: table).ignoresSafeArea().allowsHitTesting(table.held != nil) }
            // The page's name and its buttons are read against something dark, also with a paper under them.
            .overlay(alignment: .top) {
                LinearGradient(
                    stops: [
                        .init(color: Self.dark, location: 0),
                        .init(color: Self.dark.opacity(0.95), location: 0.64),
                        .init(color: Self.dark.opacity(0), location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea(edges: .top)
                .frame(height: 40)
                .opacity(table.isClose ? 1 : 0)
                .animation(Motion.says, value: table.isClose)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

// MARK: - The paper in its place

/// Feels two fingers and two taps. A single finger belongs to the page: it goes to the next floor, or back to the list.
private struct Grip: UIViewRepresentable {
    let id: AnyHashable
    let picture: UIImage
    let table: PaperTable

    func makeUIView(context: Context) -> GripView { GripView() }
    func updateUIView(_ view: GripView, context: Context) { (view.id, view.picture, view.table) = (id, picture, table) }
}

final class GripView: UIView, UIGestureRecognizerDelegate {
    fileprivate var id: AnyHashable?
    fileprivate var picture: UIImage?
    fileprivate weak var table: PaperTable?
    /// Where on the paper the fingers took hold, as a part of it.
    private var grip = CGPoint.zero

    init() {
        super.init(frame: .zero)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        pinch.delegate = self
        let taps = UITapGestureRecognizer(target: self, action: #selector(tappedTwice))
        taps.numberOfTapsRequired = 2
        addGestureRecognizer(pinch)
        addGestureRecognizer(taps)
    }
    required init?(coder: NSCoder) { nil }

    /// Two fingers that go together are the system's: they close the page.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pinch = gesture as? UIPinchGestureRecognizer else { return true }
        return pinch.scale >= 1 && pinch.velocity >= 0
    }

    /// Two fingers are seldom put down at once, and the floors have often begun to move with the first of them.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gesture is UIPinchGestureRecognizer && other.view is UIScrollView
    }

    @objc func pinched(_ pinch: UIPinchGestureRecognizer) {
        guard let hand = table?.hand, let id, let picture else { return }
        switch pinch.state {
        case .began:
            let place = pinch.location(in: self)
            grip = CGPoint(x: place.x / max(bounds.width, 1), y: place.y / max(bounds.height, 1))
            hand.lift(id, picture, from: self)
        case .changed:
            // With one finger gone the middle of them would jump to the one that is left.
            guard pinch.numberOfTouches > 1 else { return }
            hand.follow(pinch.scale, holding: grip, at: hand.onPage(pinch.location(in: self), of: self))
        case .ended, .cancelled, .failed:
            hand.letGo()
        default: break
        }
    }

    @objc func tappedTwice(_ tap: UITapGestureRecognizer) {
        guard let hand = table?.hand, let id, let picture else { return }
        let place = tap.location(in: self)
        hand.lift(id, picture, from: self)
        hand.bringCloser(CGPoint(x: place.x / max(bounds.width, 1), y: place.y / max(bounds.height, 1)))
    }
}

// MARK: - The paper that is held up

private struct Hands: UIViewRepresentable {
    let table: PaperTable
    func makeUIView(context: Context) -> Hand { Hand(table) }
    func updateUIView(_ hand: Hand, context: Context) { table.hand = hand }
}

/// As large as the whole page, and not there until a paper is held.
final class Hand: UIScrollView, UIScrollViewDelegate {
    private static let closest = 5.0
    /// What two taps give.
    private static let close = 2.4

    private let table: PaperTable
    private let paper = UIImageView()
    /// Where the paper lies on the page when nobody holds it.
    private var place = CGRect.zero
    /// Counts each time a paper is taken, so that the end of one movement does not put away the next paper.
    private var round = 0
    /// Moved by us and not by its own fingers.
    private var isLed = false

    init(_ table: PaperTable) {
        self.table = table
        super.init(frame: .zero)
        delegate = self
        contentInsetAdjustmentBehavior = .never
        // With a white paper under it the system makes the page's name and buttons ready for a light page. This one stays dark.
        if #available(iOS 26, *) { topEdgeEffect.isHidden = true }
        (showsHorizontalScrollIndicator, showsVerticalScrollIndicator) = (false, false)
        (isHidden, isUserInteractionEnabled) = (true, false)
        paper.contentMode = .scaleAspectFit
        paper.isAccessibilityElement = true
        paper.accessibilityLabel = "Planritningen på nära håll"
        addSubview(paper)
        let taps = UITapGestureRecognizer(target: self, action: #selector(putBack))
        taps.numberOfTapsRequired = 2
        addGestureRecognizer(taps)
    }
    required init?(coder: NSCoder) { nil }

    /// A point as it is on the page, however far the paper has been moved.
    func onPage(_ point: CGPoint, of view: UIView) -> CGPoint {
        let point = convert(point, from: view)
        return CGPoint(x: point.x - bounds.minX, y: point.y - bounds.minY)
    }

    // MARK: Taken and put back

    /// Taken from its place, with nothing to be seen yet: the two are the same picture on the same spot.
    fileprivate func lift(_ id: AnyHashable, _ picture: UIImage, from grip: UIView) {
        round += 1
        layer.removeAllAnimations()
        paper.layer.removeAllAnimations()
        isLed = true
        let corner = onPage(.zero, of: grip)
        // The paper as it is drawn, for one of another shape than its place.
        let part = min(grip.bounds.width / max(picture.size.width, 1), grip.bounds.height / max(picture.size.height, 1))
        let size = CGSize(width: picture.size.width * part, height: picture.size.height * part)
        place = CGRect(origin: CGPoint(x: corner.x + (grip.bounds.width - size.width) / 2, y: corner.y + (grip.bounds.height - size.height) / 2), size: size)
        (minimumZoomScale, maximumZoomScale) = (0.2, Self.closest * 4)
        zoomScale = 1
        paper.image = picture
        paper.frame = CGRect(origin: .zero, size: size)
        contentSize = size
        (contentInset, contentOffset) = (margins(at: 1), CGPoint(x: -place.minX, y: -place.minY))
        isHidden = false
        table.held = id
    }

    fileprivate func change(to picture: UIImage) { paper.image = picture }

    /// For VoiceOver, that has no fingers on the paper.
    fileprivate func take(_ id: AnyHashable, _ picture: UIImage) {
        guard table.held == nil, let grip = window.flatMap({ Self.grip(id, in: $0) }) else { return }
        lift(id, picture, from: grip)
        bringCloser(CGPoint(x: 0.5, y: 0.5))
    }

    private static func grip(_ id: AnyHashable, in view: UIView) -> GripView? {
        if let grip = view as? GripView { return grip.id == id ? grip : nil }
        return view.subviews.lazy.compactMap { Self.grip(id, in: $0) }.first
    }

    @objc func putBack() {
        guard table.held != nil else { return }
        let round = round
        isLed = true
        isUserInteractionEnabled = false
        table.isClose = false
        // As long as Motion.closes.
        move(0.28, bounce: 0) {
            self.zoomScale = 1
            (self.contentInset, self.contentOffset) = (self.margins(at: 1), CGPoint(x: -self.place.minX, y: -self.place.minY))
        } then: {
            guard round == self.round else { return }
            self.table.held = nil
            // The one in its place is drawn first.
            Task {
                try? await Task.sleep(for: .milliseconds(60))
                if round == self.round { self.isHidden = true }
            }
        }
    }

    // MARK: While two fingers hold it

    /// `grip` is the part of the paper that is to be where the fingers are.
    fileprivate func follow(_ scale: Double, holding grip: CGPoint, at fingers: CGPoint) {
        // It gives less and less beyond its ends.
        zoomScale = scale < 1 ? 1 - (1 - scale) * 0.35 : scale > Self.closest ? Self.closest + (scale - Self.closest) * 0.25 : scale
        contentOffset = CGPoint(x: grip.x * place.width * zoomScale - fingers.x, y: grip.y * place.height * zoomScale - fingers.y)
        tell()
    }

    fileprivate func letGo() { settle() }

    /// It comes towards whoever looks, with the spot that was tapped where it was.
    fileprivate func bringCloser(_ spot: CGPoint) {
        let fingers = CGPoint(x: place.minX + spot.x * place.width, y: place.minY + spot.y * place.height)
        table.isClose = true
        // As long as Motion.opens.
        move(0.42, bounce: 0.1) { self.lie(at: Self.close, holding: spot, at: fingers) } then: {}
        beFree()
    }

    /// Where the fingers left it, or back in its place when they hardly moved it.
    private func settle() {
        guard zoomScale > 1.12 else { return putBack() }
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        let spot = CGPoint(x: middle.x / max(contentSize.width, 1), y: middle.y / max(contentSize.height, 1))
        let scale = min(zoomScale, Self.closest)
        // As Motion.springsBack.
        move(0.45, bounce: 0.1) { self.lie(at: scale, holding: spot, at: CGPoint(x: self.bounds.width / 2, y: self.bounds.height / 2)) } then: {}
        beFree()
    }

    private func beFree() {
        isLed = false
        (minimumZoomScale, maximumZoomScale) = (1, Self.closest)
        isUserInteractionEnabled = true
    }

    private func lie(at scale: Double, holding spot: CGPoint, at fingers: CGPoint) {
        zoomScale = scale
        let margins = margins(at: scale)
        contentInset = margins
        func inside(_ offset: Double, _ before: Double, _ after: Double, _ paper: Double, _ page: Double) -> Double {
            min(max(offset, -before), max(-before, paper - page + after))
        }
        contentOffset = CGPoint(
            x: inside(spot.x * place.width * scale - fingers.x, margins.left, margins.right, place.width * scale, bounds.width),
            y: inside(spot.y * place.height * scale - fingers.y, margins.top, margins.bottom, place.height * scale, bounds.height)
        )
    }

    private func move(_ seconds: Double, bounce: Double, _ how: @escaping () -> Void, then: @escaping () -> Void) {
        if UIAccessibility.isReduceMotionEnabled {
            how()
            then()
        } else {
            UIView.animate(springDuration: seconds, bounce: bounce, options: .allowUserInteraction, animations: how) { _ in then() }
        }
    }

    /// Room round the paper: it stays over its place until it is larger than the page, and then its edges can be drawn as far
    /// in as to under the page's name, and up to over the button.
    private func margins(at scale: Double) -> UIEdgeInsets {
        let (wide, high) = (place.width * scale, place.height * scale)
        let middle = place.midY
        let half = min(middle - safeAreaInsets.top, bounds.height - middle)
        let beside = max(0, min(place.midX, bounds.width - place.midX) - wide / 2)
        let above = middle - min(high / 2, max(half, place.height / 2))
        let below = bounds.height - middle - min(high / 2, max(half, place.height / 2))
        return UIEdgeInsets(top: above, left: beside, bottom: below, right: beside)
    }

    private func tell() {
        let isClose = zoomScale > 1
        if table.isClose != isClose { table.isClose = isClose }
    }

    // MARK: Its own fingers

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { paper }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard !isLed else { return }
        contentInset = margins(at: zoomScale)
        tell()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        if !isLed, scale < 1.12 { putBack() }
    }

    override func accessibilityPerformEscape() -> Bool {
        guard table.held != nil else { return false }
        putBack()
        return true
    }
}
