import SwiftUI

/// The finished scan on its sheet, with the address it will have on the plan. When it has been sent only the words
/// and the buttons change: the sheet lies still, for it is the same plan that the office now has.
struct ResultView: View {
    /// How it goes for the scan on its way to the office.
    enum Sending: Equatable {
        case ready
        /// It goes by itself, also when one leaves the page.
        case sending
        case sent
        /// It is safe on the phone, and goes by itself when it can.
        case waits(String)
        /// It is safe on the phone, and nobody is signed in.
        case needsLogin
        case failed(String)

        var isOnItsWay: Bool {
            switch self {
            case .sending, .sent, .waits, .needsLogin: true
            case .ready, .failed: false
            }
        }
    }

    let house: HouseInHand
    /// Another question is up, or the scan is on its way.
    var isOpen = true
    var office: String? = nil
    let address: String
    /// The address is what the phone thinks, and nobody has said that it is right.
    let isGuess: Bool
    let sending: Sending
    let onEditAddress: () -> Void
    let onSend: () -> Void
    let onNextFloor: () -> Void
    let onNextRoom: () -> Void
    let onSignIn: () -> Void
    let onNewScan: () -> Void

    @State private var isUp = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        RitbyPage(top: 0) {
            RitbyHeading(heading)
                .contentTransition(.opacity)
            FloorSheets(house: house, isOpen: !sending.isOnItsWay) { floor in
                PlanSheet(
                    home: SheetOnPage(floor.steps.now).home, steps: Bindable(floor).steps, isOpen: isOpen && !sending.isOnItsWay && floor === house.inFront,
                    isOnTheGround: floor.level <= House.entrance, address: address, isGuess: isGuess, office: office,
                    onEditAddress: sending.isOnItsWay ? nil : onEditAddress
                )
            }
                .frame(minHeight: 300, maxHeight: .infinity)
                .padding(EdgeInsets(top: 18, leading: 8, bottom: 20, trailing: 8))
                .offset(y: isUp || reducesMotion ? 0 : 24)
            under
                .padding(.bottom, 20)
            buttons
        }
        .animation(.spring(duration: 0.4), value: sending)
        .sensoryFeedback(.success, trigger: sending) { _, now in now == .sent }
        .onAppear { withAnimation(.spring(duration: 0.45, bounce: 0.15)) { isUp = true } }
        // Whoever cannot see the page hears how it went.
        .onChange(of: sending) { _, now in
            if let words = spoken(now) { AccessibilityNotification.Announcement(words).post() }
        }
    }

    private var heading: String {
        switch sending {
        case .ready, .sending, .failed: "Skanningen är klar"
        case .sent: "Klar på datorn"
        case .waits, .needsLogin: "Sparad i telefonen"
        }
    }

    private func spoken(_ sending: Sending) -> String? {
        switch sending {
        case .ready: nil
        case .sending: "Skickar"
        case .sent: "Klar på datorn. Ligger under Skannare."
        case .waits(let why), .failed(let why): why
        case .needsLogin: "Sparad i telefonen. Logga in så skickas den."
        }
    }

    private var under: some View {
        VStack(spacing: 8) {
            switch sending {
            case .failed(let why): Text(why).foregroundStyle(Color.ritbyInk)
            case .waits(let why): Text(why).foregroundStyle(Color.ritbyInk)
            case .needsLogin: Text("Logga in så skickas den.").foregroundStyle(Color.ritbyInk)
            case .sent:
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(Color(red: 0.165, green: 0.114, blue: 0.051), Color.ritbySignal)
                    Text("Ligger under Skannare")
                        .fontWeight(.medium)
                        .foregroundStyle(Color.ritbyInk)
                }
                .accessibilityElement(children: .combine)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
            case .ready, .sending:
                let floor = house.inFront
                if let floor { Text(floor.facts.words ?? HomeModel(floor.steps.now.scan).contents) }
                // One thing at a time.
                if let words = floor?.end?.words ?? floor?.note {
                    Text(words)
                        .foregroundStyle(Color.ritbySignal)
                } else if let question = floor?.steps.now.question {
                    Text(question)
                        .foregroundStyle(Color.ritbySignal)
                } else if isGuess {
                    Text(address.contains(where: \.isNumber) ? "Stämmer adressen? Tryck för att ändra." : "Vilket nummer? Tryck för att skriva det.")
                        .foregroundStyle(Color.ritbyInk)
                }
            }
        }
        .font(.body)
        .foregroundStyle(Color.ritbySoft)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 28)
    }

    @ViewBuilder private var more: some View {
        Button("En våning till", action: onNextFloor).lineLimit(1)
        Button("Ett rum till", action: onNextRoom).lineLimit(1)
    }

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 12) {
            if sending == .needsLogin {
                Button("Logga in", action: onSignIn).buttonStyle(.ritbyMain)
                Button("Skanna nästa bostad", action: onNewScan).buttonStyle(.ritbyQuiet)
            } else if sending == .sending {
                Button {} label: { Label("Skickar…", systemImage: "arrow.up") }
                    .buttonStyle(.ritbyMain)
                    .disabled(true)
                Button("Skanna nästa bostad", action: onNewScan).buttonStyle(.ritbyQuiet)
            } else if sending.isOnItsWay {
                Button(action: onNewScan) { Label("Skanna nästa bostad", systemImage: "viewfinder") }
                    .buttonStyle(.ritbyMain)
            } else {
                // On top of each other when the text is large.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { more }
                    VStack(spacing: 12) { more }
                }
                .buttonStyle(.ritbyQuiet)
                Button(action: onSend) { Label("Skicka till kontoret", systemImage: "arrow.up") }
                    .buttonStyle(.ritbyMain)
                Button("Ny skanning", action: onNewScan)
                    .foregroundStyle(Color.ritbySoft)
                    .frame(minHeight: 44)
            }
        }
    }
}
