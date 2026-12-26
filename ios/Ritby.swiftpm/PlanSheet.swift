import SwiftUI

/// The scan on a sheet of paper, as the office will have it on its computers. When it comes up the home still
/// stands on the paper as a model, and then it lies down and is the plan.
struct PlanSheet: View {
    let home: HomeModel
    /// To press on. Without it the plan is only looked at.
    var steps: Binding<SheetSteps>? = nil
    var isOpen = true
    /// The floor lies on the ground, so what is outside it may be a terrace.
    var isOnTheGround = true
    var address: String
    /// The address is what the phone thinks, and nobody has said that it is right.
    var isGuess = false
    var office: String? = nil
    var onEditAddress: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var lying = 0.0

    static let shape = 1 / 1.414

    var body: some View {
        GeometryReader { paper in
            let wide = paper.size.width
            VStack(spacing: 0) {
                Group {
                    if let steps {
                        SheetDrawing(steps: steps, lying: lying, isOpen: isOpen, isOnTheGround: isOnTheGround)
                    } else {
                        HomeDrawing(home: home, lying: lying)
                    }
                }
                    .padding(EdgeInsets(top: wide * 0.13, leading: wide * 0.11, bottom: wide * 0.05, trailing: wide * 0.11))
                foot(wide)
                    .padding(EdgeInsets(top: 0, leading: wide * 0.09, bottom: wide * 0.075, trailing: wide * 0.09))
            }
        }
        // Behind, not around: what lies over a shape cannot be found with VoiceOver.
        .background {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color(red: 0.949, green: 0.945, blue: 0.929))
                .shadow(color: .black.opacity(0.5), radius: 17, y: 18)
        }
        .aspectRatio(Self.shape, contentMode: .fit)
        .task {
            guard lying == 0 else { return }
            if reducesMotion {
                lying = 1
            } else {
                // Long enough to see that it is the home one has just walked through.
                try? await Task.sleep(for: .milliseconds(650))
                withAnimation(.timingCurve(0.5, 0, 0.12, 1, duration: 1.5)) { lying = 1 }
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
                written(wide)
            }
            Spacer(minLength: 0)
            if let office {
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
                    Text("Skriv adressen").foregroundStyle(Self.ink.opacity(0.42))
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
