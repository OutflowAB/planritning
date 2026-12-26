import SwiftUI

/// Whose phone it is.
struct AccountView: View {
    let workspace: Workspace
    let onSignIn: () -> Void
    let onOpenWeb: (WebPlace) -> Void
    @State private var asksToSignOut = false
    @Environment(\.officeLogo) private var logo

    private var sync: Sync { workspace.sync }

    var body: some View {
        NavigationStack {
            List {
                if sync.login == nil {
                    Section {
                        Text(sync.message ?? "Logga in med samma e-post och lösenord som på webben, så finns allt på båda ställena.")
                            .foregroundStyle(Color.ritbySoft)
                        Button("Logga in", action: onSignIn)
                    }
                } else {
                    Section {
                        HStack(spacing: 14) {
                            if logo == nil { RitbyTile(size: 48) }
                            VStack(alignment: .leading, spacing: logo == nil ? 3 : 12) {
                                if let logo {
                                    LogoInBox(picture: logo.onDark, wide: 220, high: 44).accessibilityLabel(sync.office ?? "Ritby")
                                } else {
                                    Text(sync.office ?? "Ritby").fontWeight(.medium)
                                }
                                if !sync.email.isEmpty { Text(sync.email).font(.subheadline).foregroundStyle(Color.ritbySoft) }
                            }
                        }
                        .padding(.vertical, logo == nil ? 6 : 10)
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        .accessibilityElement(children: .combine)
                        LabeledContent(inStep) { if sync.waiting == 0, let time = sync.inStep { Text(When.words(for: time)) } }
                        // A web that does not count, or does not tell, has no row here.
                        if let left = workspace.library.creditsLeft { LabeledContent("Krediter kvar", value: left.formatted()) }
                    }
                    if workspace.access.hasPages {
                        Section {
                            ForEach([WebPlace.template, .office, .phones]) { place in
                                Button { onOpenWeb(place) } label: {
                                    HStack {
                                        Text(place.title)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(Color.ritbySoft)
                                            .accessibilityHidden(true)
                                    }
                                    .contentShape(Rectangle())
                                }
                            }
                        }
                    }
                    Section {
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
        .task(id: sync.login) { await workspace.library.refreshCredits() }
        .confirmationDialog("Vill du logga ut?", isPresented: $asksToSignOut, titleVisibility: .visible) {
            Button("Logga ut", role: .destructive) {
                // Whoever signs in next is asked for themselves. It is also how one takes back what one has allowed.
                UserDefaults.standard.removeObject(forKey: RedrawFlow.isAllowedKey)
                Task { await sync.signOut() }
            }
            Button("Avbryt", role: .cancel) {}
        } message: {
            if !sync.queue.isEmpty { Text("Det som inte har hunnit synkas ligger kvar i telefonen.") }
        }
    }

    private var inStep: String {
        switch sync.waiting {
        case 0: sync.inStep == nil ? "Inte synkat än" : "Allt är synkat"
        case 1: "1 skanning är på väg"
        default: "\(sync.waiting) skanningar är på väg"
        }
    }
}
