import SwiftUI

// How Ritby looks, the same as the workspace on the web: a dark table with a warm light on it, sheets of
// white paper, and one bronze button on every page.

extension Color {
    /// The button that takes you on. White text on it is easy to read.
    static let ritbyBronze = Color(red: 0.541, green: 0.384, blue: 0.224)
    static let ritbyInk = Color(red: 0.965, green: 0.957, blue: 0.941)
    static let ritbySoft = Color(red: 0.725, green: 0.718, blue: 0.694)
    /// What has just been done, and what is about to be written.
    static let ritbySignal = Color(red: 1, green: 0.784, blue: 0.498)
    /// Rows, fields and the buttons that are not the main one.
    static let ritbyGlass = Color.white.opacity(0.09)
}

/// The table that every page lies on.
struct RitbyGround: View {
    var body: some View {
        GeometryReader { place in
            let (wide, high) = (place.size.width, place.size.height)
            ZStack {
                RadialGradient(
                    stops: [
                        .init(color: Color(red: 0.212, green: 0.216, blue: 0.227), location: 0),
                        .init(color: Color(red: 0.122, green: 0.125, blue: 0.133), location: 0.5),
                        .init(color: Color(red: 0.075, green: 0.078, blue: 0.082), location: 1),
                    ],
                    center: UnitPoint(x: 0.66, y: 0.42), startRadius: 0, endRadius: high * 0.72
                )
                RadialGradient(
                    colors: [Color(red: 1, green: 0.769, blue: 0.478).opacity(0.2), .clear],
                    center: UnitPoint(x: 0.9, y: 0.2), startRadius: 0, endRadius: wide * 0.83
                )
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct RitbyButton: ButtonStyle {
    var isMain = true
    /// As wide as its words, for a button that lies on the camera's picture.
    var isSmall = false

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, isMain: isMain, isSmall: isSmall)
    }

    private struct Face: View {
        let configuration: Configuration
        let isMain: Bool
        let isSmall: Bool
        @Environment(\.isEnabled) private var isEnabled
        @ScaledMetric(relativeTo: .body) private var size = 19.0

        var body: some View {
            configuration.label
                .labelStyle(SignFirst())
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(isMain ? Color.white : Color.ritbyInk)
                .multilineTextAlignment(.center)
                // Very large text on a small phone: smaller words rather than half a word.
                .minimumScaleFactor(0.5)
                .padding(.horizontal, isSmall ? 34 : 20)
                .padding(.vertical, 12)
                .frame(maxWidth: isSmall ? nil : .infinity, minHeight: isSmall ? 54 : 56)
                .contentShape(Capsule())
                .modifier(Surface(isMain: isMain, isPressed: configuration.isPressed))
                .opacity(isEnabled ? 1 : 0.5)
        }
    }

    /// Liquid Glass on the phones that have it, with the bronze in it. It answers to the finger by itself.
    private struct Surface: ViewModifier {
        let isMain: Bool
        let isPressed: Bool

        func body(content: Content) -> some View {
            if #available(iOS 26, *) {
                content.glassEffect(.regular.tint(isMain ? Color.ritbyBronze : nil).interactive(), in: .capsule)
            } else {
                content
                    .background(isMain ? Color.ritbyBronze : Color.ritbyGlass, in: Capsule())
                    .scaleEffect(isPressed ? 0.975 : 1)
                    .animation(.spring(duration: 0.22), value: isPressed)
            }
        }
    }

    private struct SignFirst: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 10) {
                configuration.icon.fontWeight(.semibold)
                configuration.title
            }
        }
    }
}

extension ButtonStyle where Self == RitbyButton {
    static var ritbyMain: RitbyButton { RitbyButton() }
    static var ritbyQuiet: RitbyButton { RitbyButton(isMain: false) }
}

/// The second thing one can do on a page, or the way back: words alone, always right under the bronze button.
struct RitbyWords: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.body.weight(.medium))
            .foregroundStyle(Color.ritbyInk)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == RitbyWords {
    static var ritbyWords: RitbyWords { RitbyWords() }
}

/// The page's heading. It grows with the text size that is set in the phone.
struct RitbyHeading: View {
    let words: String
    @ScaledMetric(relativeTo: .largeTitle) private var size = 36.0

    init(_ words: String) { self.words = words }

    var body: some View {
        Text(words)
            .font(.system(size: size, weight: .light))
            .tracking(-0.9)
            .foregroundStyle(Color.ritbyInk)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Whose app it is, at the top of a page: the mark, and the office's logo, or its name for as long as there is no logo.
struct RitbyHeader<Aside: View>: View {
    var name = "Ritby"
    @ViewBuilder var aside: Aside
    @Environment(\.officeLogo) private var logo

    var body: some View {
        HStack(spacing: 14) {
            RitbyTile()
            Group {
                if let logo {
                    LogoInBox(picture: logo.onDark, wide: 170, high: 30)
                } else {
                    Text(name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.ritbyInk)
                        .lineLimit(1)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isStaticText)
            Spacer(minLength: 12)
            aside
        }
        .frame(minHeight: 44)
    }
}

/// The margins of a page, and scrolling for whoever has set a text so large that it does not fit.
struct RitbyPage<Content: View>: View {
    var top = 10.0
    var side = 26.0
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { place in
            ScrollView {
                AsHighAsThePage(high: place.size.height) {
                    VStack(spacing: 0) { content }
                        .padding(EdgeInsets(top: top, leading: side, bottom: 16, trailing: side))
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
    }
}

/// Fills the page, with what can shrink made smaller first. Only what still does not fit has to be scrolled to.
private struct AsHighAsThePage: Layout {
    let high: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: high)) ?? .zero
        return CGSize(width: proposal.width ?? size.width, height: max(high, size.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: high))
    }
}

/// When there is nothing to do but to read, and perhaps to try again.
struct RitbyMessage: View {
    let title: String
    let message: String
    var action: String? = nil
    var onAction: () -> Void = {}

    var body: some View {
        RitbyPage {
            Spacer()
            RitbyHeading(title)
            Text(message)
                .font(.body)
                .foregroundStyle(Color.ritbySoft)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 12)
            Spacer()
            Spacer()
            if let action {
                Button(action, action: onAction).buttonStyle(.ritbyMain)
            }
        }
    }
}

struct RitbyField: ViewModifier {
    var isActive = false

    func body(content: Content) -> some View {
        content
            .font(.body)
            .foregroundStyle(Color.ritbyInk)
            .tint(Color.ritbySignal)
            .padding(.horizontal, 18)
            .frame(minHeight: 56)
            .background(Color.ritbyGlass, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.ritbySignal, lineWidth: 1.5)
                    .opacity(isActive ? 1 : 0)
            }
            .animation(.easeOut(duration: 0.15), value: isActive)
    }
}

extension Text {
    /// What stands in a field before anything has been written there.
    static func hint(_ words: String) -> Text { Text(words).foregroundStyle(Color.ritbySoft) }
}

/// The mark as it is on the app's icon.
struct RitbyTile: View {
    var size = 40.0

    var body: some View {
        RitbyMark()
            .fill(Color(red: 0.969, green: 0.937, blue: 0.894))
            .frame(width: size * 0.545, height: size * 0.52)
            .frame(width: size, height: size)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.647, green: 0.482, blue: 0.306), Color(red: 0.518, green: 0.384, blue: 0.247)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: size / 4, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}

/// The R that is also a plan with a door in it. The same drawing as `components/layout/ritby-mark.tsx`.
nonisolated struct RitbyMark: Shape {
    func path(in rect: CGRect) -> Path {
        var mark = Path()
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        mark.move(to: at(257, 240))
        mark.addLine(to: at(600, 240))
        mark.addCurve(to: at(768, 397), control1: at(700, 240), control2: at(768, 305))
        mark.addCurve(to: at(636, 552), control1: at(768, 480), control2: at(715, 540))
        mark.addCurve(to: at(788, 746), control1: at(690, 612), control2: at(740, 675))
        for corner in [at(521, 746), at(521, 696), at(678, 696), at(557, 550), at(492, 550), at(492, 506), at(597, 506)] {
            mark.addLine(to: corner)
        }
        mark.addCurve(to: at(709, 397), control1: at(665, 506), control2: at(709, 460))
        mark.addCurve(to: at(600, 291), control1: at(709, 335), control2: at(665, 291))
        for corner in [at(312, 291), at(312, 428), at(411, 428), at(411, 471), at(312, 471), at(312, 697), at(429, 697), at(429, 746), at(257, 746)] {
            mark.addLine(to: corner)
        }
        mark.closeSubpath()
        let scale = min(rect.width / 531, rect.height / 506)
        return mark.applying(
            CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .scaledBy(x: scale, y: scale)
                .translatedBy(x: -522.5, y: -493)
        )
    }
}
