import SwiftUI

/// The finished scan on its sheet: one looks at it, puts the address right, and saves it. That is all there is to it: a saved scan
/// lies among the plans at once, and gets to the office by itself.
struct ResultView: View {
    let home: HomeModel
    var office: String? = nil
    let address: String
    /// The address is what the phone thinks, and nobody has said that it is right.
    let isGuess: Bool
    /// RoomPlan stopped by itself, so a part of the home may be missing.
    let limitReached: Bool
    var trouble: String? = nil
    let onEditAddress: () -> Void
    /// With where the paper lies on the screen, for it to fly from there.
    let onSave: (CGRect) -> Void
    /// Nil on a phone that cannot scan.
    let onScanAgain: (() -> Void)?

    @State private var paper = CGRect.zero

    var body: some View {
        RitbyPage(top: 0) {
            // A house with several floors has them here side by side, see `FloorPapers`.
            PlanSheet(home: home, address: address, isGuess: isGuess, office: office, onEditAddress: onEditAddress)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { paper = $0 }
                .frame(minHeight: 300, maxHeight: .infinity)
                .padding(EdgeInsets(top: 6, leading: 0, bottom: 18, trailing: 0))
                // The paper comes from under the buttons, and never lies over them.
                .zIndex(-1)
            Text(under.words)
                .font(.body)
                .foregroundStyle(under.isLoud ? Color.ritbyInk : Color.ritbySoft)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 28)
                .contentTransition(.opacity)
                .animation(Motion.says, value: under.words)
                .padding(.bottom, 18)
            // "En våning till" and "Ett rum till" come here, side by side and .ritbyQuiet.
            Button("Spara") { onSave(paper) }
                .buttonStyle(.ritbyMain)
            if let onScanAgain {
                Button("Skanna om", action: onScanAgain)
                    .buttonStyle(.ritbyWords)
                    .padding(.top, 6)
            }
        }
        // Whoever cannot see the page hears that it is done.
        .onAppear { AccessibilityNotification.Announcement("Skanningen är klar").post() }
    }

    /// One line, so that the paper lies still whatever is said under it.
    private var under: (words: String, isLoud: Bool) {
        if let trouble { return (trouble, true) }
        if limitReached { return ("Skanningen blev för stor och stoppades. Det som hann skannas är med. Skanna resten för sig.", true) }
        if isGuess { return (address.contains(where: \.isNumber) ? "Stämmer adressen? Tryck för att ändra." : "Vilket nummer? Tryck på adressen.", true) }
        return (home.contents, false)
    }
}
