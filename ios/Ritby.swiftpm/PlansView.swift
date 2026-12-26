import SwiftUI

/// Every plan the office has, as sheets on the table with the newest first. What was scanned here lies among them from the moment
/// it is saved. First of all lie the old drawings that are being drawn, or that are done and want to be looked at.
struct PlansView: View {
    let workspace: Workspace
    let onSignIn: () -> Void
    let onStart: () -> Void
    /// An old drawing to begin with, or one that is on its way.
    let onRedraw: (Redrawing) -> Void
    let onOpenWeb: (WebPlace) -> Void

    @State private var search = ""
    @State private var open: [Home] = []
    @State private var renamed: Home?
    @State private var deleted: Home?
    @State private var trouble: String?
    @State private var sharing = Sharing()
    @Namespace private var places
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var textSize

    private var sync: Sync { workspace.sync }
    private var library: Library { workspace.library }
    private var redraws: Redraws { workspace.redraws }

    var body: some View {
        NavigationStack(path: $open) {
            Group {
                if library.homes.isEmpty, redraws.houses.isEmpty { empty } else { sheets }
            }
            .background { RitbyGround() }
            .navigationTitle("Planritningar")
            .navigationDestination(for: Home.self) { home in
                PlanView(workspace: workspace, home: home, onOpenWeb: onOpenWeb).opensFromPlace(of: home.id, in: places)
            }
        }
        .tint(Color.ritbyInk)
        .sheet(item: $renamed) { home in
            AddressView(address: home.address ?? "", near: nil) { address in
                attempt { try await library.rename(home, to: address.isEmpty ? nil : address) }
            }
        }
        .confirmationDialog(
            "Ta bort \(deleted?.title ?? "")?", isPresented: Binding { deleted != nil } set: { if !$0 { deleted = nil } },
            titleVisibility: .visible, presenting: deleted
        ) { home in
            Button("Ta bort", role: .destructive) { attempt { for floor in home.floors { try await library.delete(floor) } } }
            Button("Avbryt", role: .cancel) {}
        } message: { home in
            Text(home.floors[0].isOnItsWay ? "Den finns bara i den här telefonen." : "Den försvinner på kontoret också.")
        }
        .alert(trouble ?? "", isPresented: Binding { trouble != nil } set: { if !$0 { trouble = nil } }) { Button("OK") {} }
        .task(id: "\(scenePhase) \(sync.login == nil)") {
            guard scenePhase == .active else { return }
            await library.refresh()
            // The web only answers when something has changed among the scans.
            while !Task.isCancelled, (try? await Task.sleep(for: .seconds(15))) != nil {
                // All of it, when that did not come the last time.
                if library.trouble == nil { await library.refreshScans() } else { await library.refresh() }
            }
        }
        .task(id: search.isEmpty) { if !search.isEmpty { await library.fetchAll() } }
    }

    private func attempt(_ what: @escaping () async throws -> Void) {
        Task {
            do { try await what() } catch { trouble = error.words }
        }
    }

    /// Two beside each other, and one alone for whoever has set a very large text.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 22, alignment: .top), count: textSize.isAccessibilitySize ? 1 : 2)
    }

    private var found: [Home] { library.homes.filter { $0.matches(search) } }

    private var sheets: some View {
        let found = found
        return ScrollView {
            // The list is from before, and may lack what the office has done since.
            if let trouble = library.trouble, sync.login != nil {
                Text(trouble == URLError(.notConnectedToInternet).words ? Outbox.noNetwork : trouble)
                    .font(.subheadline)
                    .foregroundStyle(Color.ritbySoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .scenePadding(.horizontal)
                    .padding(.top, 4)
            }
            LazyVGrid(columns: columns, spacing: 30) {
                if search.isEmpty {
                    ForEach(redraws.houses) { house in
                        Button { onRedraw(.kept(house.id)) } label: { RedrawTile(redraws: redraws, house: house) }
                            .buttonStyle(PaperPress())
                    }
                }
                ForEach(found) { home in
                    Button { openFromPlace { open.append(home) } } label: {
                        HomeTile(workspace: workspace, home: home, places: places)
                    }
                    .buttonStyle(PaperPress())
                    .contextMenu {
                        Button("Dela", systemImage: "square.and.arrow.up") {
                            attempt { try await sharing.share(home.floors, of: home, as: .pdf, from: workspace) }
                        }
                        Button("Byt adress", systemImage: "pencil") { renamed = home }
                        if home.floors.allSatisfy(\.canDelete) {
                            Button("Ta bort", systemImage: "trash", role: .destructive) { deleted = home }
                        }
                    }
                }
            }
            .scenePadding(.horizontal)
            .padding(EdgeInsets(top: 12, leading: 0, bottom: 30, trailing: 0))
            if found.isEmpty, !search.isEmpty, !library.hasMore {
                Text("Ingen planritning med den adressen.")
                    .foregroundStyle(Color.ritbySoft)
                    .scenePadding(.horizontal)
            }
            if library.hasMore {
                ProgressView()
                    .tint(Color.ritbySoft)
                    .padding(.bottom, 30)
                    .task(id: library.homes.count) {
                        // Tried again for as long as one looks at it.
                        while library.hasMore, !Task.isCancelled {
                            await library.fetchMore()
                            try? await Task.sleep(for: .seconds(3))
                        }
                    }
            }
        }
        .searchable(text: $search, prompt: "Sök adress")
        .refreshable {
            sync.sendNow()
            await library.refresh()
        }
        .safeAreaInset(edge: .bottom) {
            if sync.login == nil {
                Button("Logga in", action: onSignIn)
                    .buttonStyle(.ritbyMain)
                    .padding(EdgeInsets(top: 0, leading: 26, bottom: 12, trailing: 26))
            }
        }
    }

    /// What stands there when there is no plan to show.
    @ViewBuilder private var empty: some View {
        if sync.login == nil {
            Empty(words: "Logga in med samma konto som på webben, så ser ni kontorets planritningar.", action: "Logga in", onAction: onSignIn)
        } else if let trouble = library.trouble {
            Empty(words: trouble, action: "Försök igen") { Task { await library.refresh() } }
        } else if library.isFetched, workspace.canScan {
            Empty(words: "Här samlas det ni skannar och fotar, och det finns på webben samtidigt.", action: "Starta skanning", onAction: onStart)
        } else if library.isFetched {
            Empty(words: "Här samlas det ni fotar och det kollegorna skannar, och det finns på webben samtidigt.", action: "Fota ritningen") { onRedraw(.new) }
        } else {
            ProgressView().tint(Color.ritbySoft).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private struct Empty: View {
        let words: String
        let action: String
        let onAction: () -> Void

        var body: some View {
            RitbyPage(top: 4, side: 20) {
                Text(words)
                    .foregroundStyle(Color.ritbySoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
                Button(action, action: onAction).buttonStyle(.ritbyMain)
            }
        }
    }
}

/// A paper gives a little when it is pressed.
private struct PaperPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.22), value: configuration.isPressed)
    }
}

/// The address under a sheet, and one quiet line.
private struct TileWords: View {
    let title: String
    let says: String
    var isLoud = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(Color.ritbyInk)
            Text(says)
                .font(.subheadline)
                .foregroundStyle(isLoud ? Color.ritbySignal : Color.ritbySoft)
                .contentTransition(.opacity)
                .animation(Motion.says, value: says)
        }
        .lineLimit(2)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct HomeTile: View {
    let workspace: Workspace
    let home: Home
    let places: Namespace.ID

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            paper
                .isPlace(of: home.id, in: places)
                .background { PaperPile(floors: home.floors.count) }
                .landsHere(home.id, workspace.landing)
                // The address on it is read under it.
                .accessibilityHidden(true)
            TileWords(title: home.title, says: says)
        }
        .accessibilityElement(children: .combine)
    }

    /// One that was scanned here is drawn by the phone also when it has come to the office, as it is when it is opened.
    @ViewBuilder private var paper: some View {
        let floor = home.floors[0]
        if let scan = floor.drawing {
            PaperAtAnySize { PlanSheet(page: .of(scan), address: floor.address ?? "", office: workspace.sync.office, comesUp: false) }
        } else {
            PlanPaper(library: workspace.library, plan: floor, office: workspace.sync.office)
        }
    }

    private var says: String {
        if home.floors[0].isOnItsWay, let scan = home.floors[0].own { return workspace.sync.words(for: scan) }
        let time = When.words(for: home.createdAt, withTime: true)
        // "i dag 21.39" stays on one line, also when the two of them need one each.
        return home.floors.count > 1 ? "\(home.floors.count) våningar, \(time.lowercased().replacing(" ", with: "\u{a0}"))" : time
    }
}

/// An old drawing on its way to becoming a plan.
private struct RedrawTile: View {
    let redraws: Redraws
    let house: Redraws.House

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            OldPaper(redraws: redraws, floor: house.floors[0].id, isBeingDrawn: house.isBusy && !house.asks)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .aspectRatio(PlanSheet.shape, contentMode: .fit)
            TileWords(title: house.address ?? "Utan adress", says: says, isLoud: house.asks)
        }
        .accessibilityElement(children: .combine)
    }

    private var says: String {
        if house.floors.contains(where: { if case .ready = $0.step { true } else { false } }) { return "Klar att titta på" }
        return house.asks ? "Blev inte klar" : redraws.message ?? "Ritas om"
    }
}
