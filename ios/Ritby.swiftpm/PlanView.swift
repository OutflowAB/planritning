import SwiftUI

/// One plan, as large as the phone allows, and the button that shares it. A house has its floors beside each other. What one does
/// more seldom lies under "Mer".
struct PlanView: View {
    let workspace: Workspace
    /// As it was when it was opened. The list may have heard something newer.
    let home: Home
    let onOpenWeb: (WebPlace) -> Void

    /// The floor that is shown. Nil is the first.
    @State private var shown: Plan.ID?
    /// The sheets as large as they can be looked at. They go away with the page, and the list only keeps small ones.
    @State private var sheets: [Plan.ID: UIImage] = [:]
    /// The sheet of the floor that is shown is not here, and not to be had just now.
    @State private var isWaiting = false
    @State private var table = PaperTable()
    @State private var sharing = Sharing()
    @State private var compared: Plan?
    @State private var isRenaming = false
    @State private var asksToDelete = false
    @State private var isAsking = false
    @State private var trouble: String?
    @Environment(\.dismiss) private var dismiss

    private var library: Library { workspace.library }
    private var now: Home { library.homes.first { $0.id == home.id } ?? home }
    private var plan: Plan { now.floors.first { $0.id == shown } ?? now.floors[0] }

    var body: some View {
        FloorPapers(floors: now.floors, shown: $shown, name: { now.name(of: $0) ?? "" }) { floor in
            paper(floor)
                .canComeCloser(floor.id, picture: sheets[floor.id], on: table)
                .comesFromPlace(of: home.id)
                .accessibilityElement()
                .accessibilityLabel("Planritning, \([now.title, now.name(of: floor)].compactMap(\.self).joined(separator: ", "))")
        }
        .scrollDisabled(table.held != nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(EdgeInsets(top: 6, leading: now.floors.count == 1 ? 26 : 0, bottom: 0, trailing: now.floors.count == 1 ? 26 : 0))
        .holdsPapers(table)
        .safeAreaInset(edge: .bottom, spacing: 0) { under }
        .background { RitbyGround() }
        .navigationTitle(now.title)
        .navigationBarTitleDisplayMode(.inline)
        // The page has one thing to look at and one to press.
        .toolbar(.hidden, for: .tabBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { more } }
        .task(id: plan) { await fetchSheet() }
        .sheet(item: $compared) { ComparePage(workspace: workspace, plan: $0) }
        .sheet(isPresented: $isRenaming) {
            AddressView(address: now.address ?? "", near: nil) { address in
                attempt { try await library.rename(now, to: address.isEmpty ? nil : address) }
            }
        }
        .confirmationDialog("Ta bort \(nameToDelete)?", isPresented: $asksToDelete, titleVisibility: .visible) {
            Button("Ta bort", role: .destructive) {
                attempt {
                    let isLast = now.floors.count == 1
                    try await library.delete(plan)
                    if isLast { dismiss() }
                }
            }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text(plan.isOnItsWay ? "Den finns bara i den här telefonen." : "Den försvinner på kontoret också.")
        }
        // Only today's web can leave this open, and only when it cannot be found out in any other way.
        .confirmationDialog("Finns \(now.title) redan bland planritningarna på webben?", isPresented: $isAsking, titleVisibility: .visible, presenting: asks) { scan in
            Button("Ja, den finns där") {
                attempt {
                    await workspace.sync.discard(scan.file)
                    dismiss()
                }
            }
            Button("Nej, spara den") { attempt { try await workspace.sync.save(scan.file) } }
            Button("Avbryt", role: .cancel) {}
        }
        .onChange(of: asks != nil, initial: true) { isAsking = asks != nil }
        .alert(trouble ?? "", isPresented: Binding { trouble != nil } set: { if !$0 { trouble = nil } }) { Button("OK") {} }
    }

    /// The small picture from the list, so that a plan never opens as an empty paper, and over it the sheet when that has come.
    private func paper(_ floor: Plan) -> some View {
        ZStack {
            if let scan = floor.drawing {
                PaperAtAnySize { PlanSheet(page: .of(scan), address: floor.address ?? "", office: workspace.sync.office, comesUp: false) }
            } else {
                PlanPaper(library: library, plan: floor, office: workspace.sync.office)
                if let sheet = sheets[floor.id] {
                    Image(uiImage: sheet)
                        .resizable()
                        .scaledToFit()
                        .background { GeometryReader { PaperFace(wide: $0.size.width) } }
                        // As one, or the paper would come before what is drawn on it.
                        .compositingGroup()
                        .transition(.opacity)
                }
            }
        }
    }

    private var under: some View {
        VStack(spacing: 18) {
            Text(says)
                .font(.subheadline)
                .foregroundStyle(Color.ritbySoft)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .animation(Motion.says, value: says)
                // Nothing to read on the paper but the paper.
                .opacity(table.isClose ? 0 : 1)
                .animation(Motion.says, value: table.isClose)
            Button { share(now.floors, as: .pdf) } label: { Label(sharing.isSlow ? "Hämtar" : "Dela", systemImage: "square.and.arrow.up") }
                .buttonStyle(.ritbyMain)
                .animation(Motion.says, value: sharing.isSlow)
        }
        .padding(EdgeInsets(top: 18, leading: 26, bottom: 16, trailing: 26))
    }

    private var more: some View {
        Menu("Mer", systemImage: "ellipsis") {
            Section {
                Button("Dela som bild", systemImage: "photo") { share(now.floors, as: .picture) }
                if now.floors.count > 1, let name = now.name(of: plan) {
                    Button("Dela bara \(name.lowercased(with: Locale(identifier: "sv_SE")))", systemImage: "doc") { share([plan], as: .pdf) }
                }
            }
            Section {
                if plan.originalId != nil {
                    Button("Jämför med den gamla", systemImage: "rectangle.on.rectangle") { compared = plan }
                }
                Button("Byt adress", systemImage: "pencil") { isRenaming = true }
                if workspace.access.hasPages, plan.filePath != nil {
                    Button("Redigera", systemImage: "square.and.pencil") { onOpenWeb(.draw(plan)) }
                }
            }
            if plan.canDelete {
                Section { Button("Ta bort", systemImage: "trash", role: .destructive) { asksToDelete = true } }
            }
        }
    }

    private var asks: Outbox.Waiting? { plan.isOnItsWay && plan.own?.asks == true ? plan.own : nil }
    /// One floor of a house goes, and not the house.
    private var nameToDelete: String { now.floors.count > 1 ? now.name(of: plan) ?? now.title : now.title }

    private var says: String {
        if plan.isOnItsWay, let scan = plan.own { return workspace.sync.words(for: scan) }
        return isWaiting ? Outbox.noNetwork : When.words(for: plan.createdAt, withTime: true)
    }

    /// Asked for again for as long as one looks at it: the network may be on its way back.
    private func fetchSheet() async {
        isWaiting = false
        // This phone draws it itself, and not while the page is on its way up.
        if plan.drawing != nil { try? await Task.sleep(for: .milliseconds(500)) }
        while !Task.isCancelled {
            if let sheet = await library.largeSheet(of: plan, office: workspace.sync.office, logo: workspace.logo.faces) {
                guard !Task.isCancelled else { return }
                isWaiting = false
                // The floors beside it are kept, and no more: a sheet takes a lot of the phone's memory.
                let place = now.floors.firstIndex { $0.id == plan.id } ?? 0
                let near = Set(now.floors.indices.filter { abs($0 - place) <= 1 }.map { now.floors[$0].id })
                withAnimation(Motion.says) { sheets = sheets.filter { near.contains($0.key) }.merging([plan.id: sheet]) { $1 } }
                return
            }
            isWaiting = true
            try? await Task.sleep(for: .seconds(6))
        }
    }

    private func share(_ floors: [Plan], as kind: PlanFile.Kind) {
        attempt { try await sharing.share(floors, of: now, as: kind, from: workspace) }
    }

    private func attempt(_ what: @escaping () async throws -> Void) {
        Task {
            do { try await what() } catch { trouble = error.words }
        }
    }
}
