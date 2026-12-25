import SwiftUI

/// Whose phone it is.
struct AccountView: View {
    let sync: Sync
    let onSignIn: () -> Void
    @State private var asksToSignOut = false

    var body: some View {
        NavigationStack {
            List {
                if sync.login == nil {
                    Section {
                        Text(sync.message ?? "Logga in med samma e-post och lösenord som på webben, så kommer det du skannar till kontoret.")
                            .foregroundStyle(Color.ritbySoft)
                        Button("Logga in", action: onSignIn)
                    }
                } else {
                    Section {
                        HStack(spacing: 14) {
                            RitbyTile(size: 48)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(sync.office ?? "Ritby").fontWeight(.medium)
                                if !sync.email.isEmpty { Text(sync.email).font(.subheadline).foregroundStyle(Color.ritbySoft) }
                            }
                        }
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .combine)
                        LabeledContent("Senast synkad", value: sync.inStep.map { When.words(for: $0) } ?? "inte än")
                        if sync.waiting > 0 { LabeledContent("Väntar på att skickas", value: "\(sync.waiting)") }
                    }
                    Section {
                        Link("Öppna Skannare på webben", destination: sync.scansPage)
                        Button("Logga ut") { asksToSignOut = true }
                    }
                }
                Section {
                    Link("Så hanterar vi uppgifter", destination: Sync.webApp.appending(path: "integritet"))
                    LabeledContent("Version", value: AboutPhone.appVersion)
                }
            }
            .listRowBackground(Color.ritbyGlass)
            .foregroundStyle(Color.ritbyInk)
            .scrollContentBackground(.hidden)
            .background { RitbyGround() }
            .navigationTitle("Konto")
        }
        .tint(Color.ritbyInk)
        .confirmationDialog("Vill du logga ut?", isPresented: $asksToSignOut, titleVisibility: .visible) {
            Button("Logga ut", role: .destructive) { Task { await sync.signOut() } }
            Button("Avbryt", role: .cancel) {}
        } message: {
            if sync.waiting > 0 { Text("Det som väntar på att skickas ligger kvar i telefonen tills någon loggar in igen.") }
        }
    }
}
