import SwiftUI

/// The finished scan on its sheet: one looks at it, puts right what is not, and saves it. That is all there is to it: a saved scan
/// lies among the plans at once, and gets to the office by itself.
struct ResultView: View {
    let house: HouseInHand
    /// Another question is up.
    var isOpen = true
    var office: String? = nil
    let address: String
    /// The address is what the phone thinks, and nobody has said that it is right.
    let isGuess: Bool
    var trouble: String? = nil
    let onEditAddress: () -> Void
    /// With where the paper lies on the screen, for it to fly from there.
    let onSave: (CGRect) -> Void
    /// What needs the camera. Nil on a phone that cannot scan.
    let onMore: More?

    struct More {
        let floor, room, again: () -> Void
    }

    @State private var paper = CGRect.zero

    var body: some View {
        RitbyPage(top: 0) {
            FloorSheets(house: house, isOpen: isOpen) { floor in
                PlanSheet(
                    page: SheetOnPage(floor.steps.now), steps: Bindable(floor).steps, isOpen: isOpen && floor === house.inFront,
                    isOnTheGround: floor.level <= House.entrance, address: address, isGuess: isGuess, office: office, onEditAddress: onEditAddress,
                    canGetUp: house.floors.count == 1
                )
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if floor === house.inFront { paper = $0 } }
            }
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
            if let onMore, ScanParts.floors || ScanParts.anotherRoom {
                // On top of each other when the text is large.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { more(onMore) }
                    VStack(spacing: 12) { more(onMore) }
                }
                .buttonStyle(.ritbyQuiet)
                .padding(.bottom, 12)
            }
            Button("Spara") { onSave(paper) }
                .buttonStyle(.ritbyMain)
            if let onMore {
                Button("Skanna om", action: onMore.again)
                    .buttonStyle(.ritbyWords)
                    .padding(.top, 6)
            }
        }
        // Whoever cannot see the page hears that it is done.
        .onAppear { AccessibilityNotification.Announcement("Skanningen är klar").post() }
    }

    @ViewBuilder private func more(_ more: More) -> some View {
        if ScanParts.floors { Button("En våning till", action: more.floor).lineLimit(1) }
        if ScanParts.anotherRoom { Button("Ett rum till", action: more.room).lineLimit(1) }
    }

    /// One thing at a time, so that the paper lies still whatever is said under it.
    private var under: (words: String, isLoud: Bool) {
        if let trouble { return (trouble, true) }
        guard let floor = house.inFront else { return ("", false) }
        if let words = floor.end?.words ?? floor.note ?? floor.steps.now.question { return (words, true) }
        if isGuess { return (address.contains(where: \.isNumber) ? "Stämmer adressen? Tryck för att ändra." : "Vilket nummer? Tryck på adressen.", true) }
        return ((ScanParts.facts ? floor.facts.words : nil) ?? HomeModel(floor.steps.now.scan).contents, false)
    }
}
