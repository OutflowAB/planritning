import SwiftUI

/// The scan on a sheet of paper, as the office will have it on its computers. When it comes up the home stands on the dark table
/// as a model, as on the first page. Then the paper comes in under it, and it lies down and is the plan. Pulled at, the home gets
/// up again and turns with the finger.
struct PlanSheet: View {
    /// The home and what lies outside it.
    let page: SheetOnPage
    /// To press on. Without it the plan is only looked at.
    var steps: Binding<SheetSteps>? = nil
    var isOpen = true
    /// The floor lies on the ground, so what is outside it may be a terrace.
    var isOnTheGround = true
    var address: String
    /// The address is what the phone thinks, and nobody has said that it is right.
    var isGuess = false
    var office: String? = nil
    /// Written on a sheet of a house that is given away, where no name stands under it.
    var floor: String? = nil
    var onEditAddress: (() -> Void)? = nil
    /// False where the plan has been seen already, as in the list.
    var comesUp = true
    /// Pulled at, the home gets up. Not where a finger goes from one floor to the next: the two would fight over it.
    var canGetUp = true

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.officeLogo) private var logo
    /// 0 is a home on the table, 1 a plan on its paper.
    @State private var lying = 0.0
    @State private var turned = 70.0
    @State private var isFlat = false
    @GestureState(resetTransaction: Transaction(animation: Motion.springsBack)) private var pulled = CGSize.zero

    static let shape = 1 / 1.414

    var body: some View {
        GeometryReader { paper in
            let wide = paper.size.width
            VStack(spacing: 0) {
                Group {
                    let (turn, lying) = (Angle.degrees(turned + pulled.width * 0.4), down * (1 - gotUp))
                    if let steps {
                        SheetDrawing(steps: steps, turn: turn, lying: lying, isOpen: isOpen, isOnTheGround: isOnTheGround)
                    } else {
                        SheetPicture(page: page, turn: turn, lying: lying)
                    }
                }
                    .padding(EdgeInsets(top: wide * 0.13, leading: wide * 0.11, bottom: wide * 0.05, trailing: wide * 0.11))
                    .contentShape(Rectangle())
                    .gesture(getsUp, including: canGetUp && comesUp && !reducesMotion ? .all : .subviews)
                foot(wide)
                    .padding(EdgeInsets(top: 0, leading: wide * 0.09, bottom: wide * 0.075, trailing: wide * 0.09))
                    // Written when the paper is there to write on.
                    .modifier(Written(part: down))
            }
        }
        // Behind, not around: what lies over a shape cannot be found with VoiceOver.
        .background { GeometryReader { SlidesIn(part: down, wide: $0.size.width) } }
        .aspectRatio(Self.shape, contentMode: .fit)
        .sensoryFeedback(Feel.liesFlat, trigger: isFlat) { _, isFlat in isFlat }
        .task {
            guard comesUp, lying == 0 else { return }
            if reducesMotion {
                lying = 1
                return
            }
            // It turns in, long enough to see that it is the home one has just walked through.
            withAnimation(.timingCurve(0.2, 0.7, 0.3, 1, duration: 1.1)) { turned = 45 }
            try? await Task.sleep(for: .milliseconds(550))
            withAnimation(Motion.liesDown, completionCriteria: .logicallyComplete) { lying = 1 } completion: { isFlat = true }
        }
    }

    /// The paper comes from below and lies there before the home does.
    private struct SlidesIn: View, Animatable {
        var part: Double
        let wide: Double
        var animatableData: Double { get { part } set { part = newValue } }

        var body: some View {
            let isThere = min(1, max(0, part / 0.6))
            PaperFace(wide: wide)
                .offset(y: wide * 0.55 * pow(1 - isThere, 2))
                .opacity(min(1, isThere * 8))
        }
    }

    private struct Written: ViewModifier, Animatable {
        var part: Double
        var animatableData: Double { get { part } set { part = newValue } }
        func body(content: Content) -> some View { content.opacity(max(0, (part - 0.7) / 0.3)) }
    }

    private var down: Double { comesUp ? lying : 1 }
    /// Pulled upwards the home follows the finger: halfway up the paper it stands. To the sides it is the floors that move.
    private var gotUp: Double { min(1, max(0, Double(-pulled.height) / 190)) }
    private var getsUp: some Gesture {
        DragGesture(minimumDistance: 14)
            .updating($pulled) { drag, pulled, _ in
                guard pulled != .zero || abs(drag.translation.height) > abs(drag.translation.width) else { return }
                pulled = drag.translation
            }
            .onChanged { _ in isFlat = false }
            .onEnded { _ in
                Task {
                    try? await Task.sleep(for: .milliseconds(320))
                    isFlat = true
                }
            }
    }

    private func foot(_ wide: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let onEditAddress {
                Button(action: onEditAddress) { written(wide).contentShape(Rectangle().inset(by: -10)) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(address.isEmpty ? "Skriv adressen" : "Adress, \(address)")
                    .accessibilityHint(address.isEmpty ? "" : "Tryck för att ändra")
            } else {
                VStack(alignment: .leading, spacing: wide * 0.006) {
                    written(wide)
                    if let floor {
                        Text(floor)
                            .font(.system(size: wide * 0.036))
                            .foregroundStyle(Self.ink)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
            if let logo {
                LogoInBox(picture: logo.onLight, wide: wide * 0.3, high: wide * 0.1, alignment: .bottomTrailing)
                    .accessibilityLabel(office ?? "")
            } else if let office {
                Text(office)
                    .font(.system(size: wide * 0.036, weight: .medium))
                    .foregroundStyle(Self.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: wide * 0.3, alignment: .trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(minHeight: wide * 0.13, alignment: .bottom)
    }

    private func written(_ wide: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Group {
                if address.isEmpty {
                    // Nothing to write on where the sheet is only looked at, and not on one that is given away.
                    Text(onEditAddress == nil ? " " : "Skriv adressen").foregroundStyle(Self.ink.opacity(0.42))
                } else {
                    let parts = AddressParts(address)
                    Text("\(Text(parts.street).foregroundStyle(Self.ink))\(Text(parts.number).foregroundStyle(Color.ritbyBronze))")
                }
            }
            .font(.system(size: wide * (address.isEmpty ? 0.07 : 0.09)))
            .tracking(-0.5)
            .lineLimit(1)
            .minimumScaleFactor(0.45)
            if onEditAddress != nil {
                Image(systemName: "pencil")
                    .font(.system(size: wide * 0.048, weight: .medium))
                    .foregroundStyle(Self.ink.opacity(isGuess || address.isEmpty ? 0.75 : 0.4))
            }
        }
        .contentTransition(.opacity)
        .animation(.easeOut(duration: 0.35), value: address)
    }

    private static let ink = Color(red: 0.078, green: 0.129, blue: 0.11)
}
