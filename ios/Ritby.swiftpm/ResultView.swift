import SwiftUI

/// The finished scan on its sheet, with the address it will have on the plan. When it has been sent only the words
/// and the buttons change: the sheet lies still, for it is the same plan that the office now has.
struct ResultView: View {
    /// How it goes for the scan on its way to the office.
    enum Sending: Equatable {
        case ready
        case sending
        case sent
        /// It is safe on the phone, and goes by itself when it can.
        case waits(String)
        /// It is safe on the phone, and nobody is signed in.
        case needsLogin
        case failed(String)

        var isOnItsWay: Bool {
            switch self {
            case .sent, .waits, .needsLogin: true
            case .ready, .sending, .failed: false
            }
        }
    }

    let home: HomeModel
    var office: String? = nil
    @Binding var address: String
    /// The address is what the phone thinks, and nobody has said that it is right.
    let isGuess: Bool
    /// RoomPlan stopped by itself, so a part of the home may be missing.
    let limitReached: Bool
    let sending: Sending
    let onEditAddress: () -> Void
    let onSend: () -> Void
    let onSignIn: () -> Void
    let onNewScan: () -> Void

    @State private var isUp = false
    @State private var asksToStartOver = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        RitbyPage(top: 0) {
            RitbyHeading(heading)
                .contentTransition(.opacity)
            PlanSheet(home: home, address: address, isGuess: isGuess, office: office, onEditAddress: sending == .ready ? onEditAddress : nil)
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
        .confirmationDialog("Skanningen är inte skickad", isPresented: $asksToStartOver, titleVisibility: .visible) {
            Button("Skanna på nytt", role: .destructive, action: onNewScan)
            Button("Behåll den här", role: .cancel) {}
        } message: {
            Text("Den försvinner när du börjar om.")
        }
    }

    private var heading: String {
        switch sending {
        case .ready, .sending, .failed: "Skanningen är klar"
        case .sent: "Klar på datorn"
        case .waits, .needsLogin: "Sparad i telefonen"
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
                if limitReached {
                    Text("Skanningen blev för stor och stoppades. Det som hann skannas är med. Skanna resten för sig.")
                        .foregroundStyle(Color.ritbySignal)
                } else {
                    Text(home.contents)
                }
                if isGuess {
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

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 12) {
            if sending == .needsLogin {
                Button("Logga in", action: onSignIn).buttonStyle(.ritbyMain)
                Button("Skanna nästa bostad", action: onNewScan).buttonStyle(.ritbyQuiet)
            } else if sending.isOnItsWay {
                Button(action: onNewScan) { Label("Skanna nästa bostad", systemImage: "viewfinder") }
                    .buttonStyle(.ritbyMain)
            } else {
                Button(action: onSend) {
                    Label(sending == .sending ? "Skickar…" : "Skicka till kontoret", systemImage: "arrow.up")
                }
                .buttonStyle(.ritbyMain)
                Button("Ny skanning") { asksToStartOver = true }
                    .buttonStyle(.ritbyQuiet)
            }
        }
        .disabled(sending == .sending)
    }
}
