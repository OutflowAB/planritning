import SwiftUI

/// The office's scans, the same as under Skannare on the web. What waits to be sent lies on top.
struct ScansView: View {
    let sync: Sync
    let onSignIn: () -> Void
    let onStart: () -> Void
    /// A scan that is only on this phone.
    let onOpen: (Outbox.Waiting) -> Void

    @State private var renamed: Scan?
    @State private var deleted: Scan?
    @State private var thrown: Outbox.Waiting?
    @State private var trouble: String?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            Group {
                if sync.queue.isEmpty, let empty { empty } else { list }
            }
            .background { RitbyGround() }
            .navigationTitle("Skanningar")
            .navigationDestination(for: Scan.self) { ScanView(sync: sync, scan: $0) }
        }
        .tint(Color.ritbyInk)
        .sheet(item: $renamed) { scan in
            AddressView(address: scan.name ?? "", near: nil) { name in
                Task {
                    do { try await sync.rename(scan, to: name.isEmpty ? nil : name) } catch { trouble = error.words }
                }
            }
        }
        .confirmationDialog(
            "Ta bort \(deleted?.title ?? "")?", isPresented: Binding { deleted != nil } set: { if !$0 { deleted = nil } },
            titleVisibility: .visible, presenting: deleted
        ) { scan in
            Button("Ta bort", role: .destructive) {
                Task {
                    do { try await sync.delete(scan) } catch { trouble = error.words }
                }
            }
            Button("Avbryt", role: .cancel) {}
        } message: { _ in
            Text("Den försvinner på kontoret också.")
        }
        .confirmationDialog(
            "Släng skanningen?", isPresented: Binding { thrown != nil } set: { if !$0 { thrown = nil } },
            titleVisibility: .visible, presenting: thrown
        ) { scan in
            Button("Släng", role: .destructive) { Task { await sync.discard(scan.file) } }
            Button("Avbryt", role: .cancel) {}
        } message: { scan in
            Text(
                scan.isKept && !scan.mayHaveArrived
                    ? "Den finns bara i den här telefonen." : "Den tas bort från telefonen. Har den redan kommit fram ligger den kvar på kontoret."
            )
        }
        .alert(trouble ?? "", isPresented: Binding { trouble != nil } set: { if !$0 { trouble = nil } }) { Button("OK") {} }
        .task(id: scenePhase) {
            // The web only answers when something has changed.
            while scenePhase == .active, !Task.isCancelled {
                await sync.refresh()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    private func says(_ scan: Outbox.Waiting) -> String {
        if let why = scan.refusal { return why }
        if scan.isKept { return "Inte skickad" }
        return sync.message ?? (sync.login == nil ? "Skickas när du har loggat in" : "Skickas nu")
    }

    private var list: some View {
        List {
            ForEach(sync.queue) { scan in
                Button { onOpen(scan) } label: { WaitingRow(scan: scan, says: says(scan)) }
                    .modifier(RitbyRow())
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Släng", systemImage: "trash") { thrown = scan }.tint(.red)
                    }
            }
            ForEach(sync.scans ?? []) { scan in
                NavigationLink(value: scan) { ScanRow(sync: sync, scan: scan) }
                    .modifier(RitbyRow())
                    .swipeActions {
                        if scan.canDelete {
                            Button("Ta bort", systemImage: "trash") { deleted = scan }.tint(.red)
                        }
                        Button("Byt adress", systemImage: "pencil") { renamed = scan }.tint(Color.ritbyBronze)
                    }
            }
            if sync.hasMore {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .task(id: sync.scans?.count) {
                        // Tried again for as long as one looks at it.
                        while sync.hasMore, !Task.isCancelled {
                            await sync.fetchMore()
                            try? await Task.sleep(for: .seconds(3))
                        }
                    }
            }
        }
        .listStyle(.insetGrouped)
        .listRowSpacing(10)
        .scrollContentBackground(.hidden)
        .refreshable {
            sync.sendNow()
            await sync.refresh()
        }
    }

    /// What stands there instead of a list, when there is none.
    private var empty: Empty? {
        if sync.login == nil {
            return Empty(words: "Logga in med samma konto som på webben, så ser du kontorets skanningar här.", action: "Logga in", onAction: onSignIn)
        }
        if sync.hasNoList {
            return Empty(words: "Det du har skickat ligger under Skannare på webben.", action: "Öppna Skannare", page: sync.scansPage)
        }
        guard let scans = sync.scans else { return Empty(isWaiting: true) }
        return scans.isEmpty ? Empty(words: "Här samlas det ni skannar, och det finns under Skannare på webben samtidigt.", action: "Starta skanning", onAction: onStart) : nil
    }

    private struct Empty: View {
        var words = ""
        var action = ""
        var page: URL? = nil
        var isWaiting = false
        var onAction: () -> Void = {}

        var body: some View {
            RitbyPage(top: 4) {
                Text(words)
                    .foregroundStyle(Color.ritbySoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
                if isWaiting {
                    ProgressView().tint(Color.ritbySoft)
                    Spacer()
                } else if let page {
                    Link(action, destination: page).buttonStyle(.ritbyMain)
                } else {
                    Button(action, action: onAction).buttonStyle(.ritbyMain)
                }
            }
        }
    }
}

private struct RitbyRow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 18))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.ritbyGlass)
    }
}

private struct RowWords: View {
    let title: String
    let says: String
    var isLoud = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.body.weight(.medium))
                .foregroundStyle(Color.ritbyInk)
                .lineLimit(2)
            Text(says)
                .font(.subheadline)
                .foregroundStyle(isLoud ? Color.ritbyInk : Color.ritbySoft)
                .lineLimit(3)
        }
    }
}

private struct WaitingRow: View {
    let scan: Outbox.Waiting
    let says: String
    private let home: HomeModel

    init(scan: Outbox.Waiting, says: String) {
        (self.scan, self.says) = (scan, says)
        home = HomeModel(scan.scan)
    }

    var body: some View {
        HStack(spacing: 16) {
            HomeDrawing(home: home, lying: 1, isSmall: true)
                .padding(7)
                .frame(width: 54, height: 76)
                .background(Color(red: 0.949, green: 0.945, blue: 0.929), in: RoundedRectangle(cornerRadius: 2))
            RowWords(title: [scan.name ?? "Utan adress", scan.label?.floor].compactMap(\.self).joined(separator: ", "), says: says, isLoud: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ScanRow: View {
    let sync: Sync
    let scan: Scan

    var body: some View {
        HStack(spacing: 16) {
            Sheet(sync: sync, address: scan.thumb)
                .frame(width: 54, height: 76)
            RowWords(title: scan.title, says: When.words(for: scan.sentAt, withTime: true))
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A picture of a plan from the web.
private struct Sheet: View {
    let sync: Sync
    let address: String
    @State private var picture: UIImage?

    var body: some View {
        ZStack {
            if let picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 2))
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 5)
                    .transition(.opacity)
            } else {
                RoundedRectangle(cornerRadius: 2).fill(Color.ritbyGlass)
            }
        }
        .task(id: address) {
            guard let data = await sync.picture(address), let found = UIImage(data: data) else { return }
            withAnimation(.easeOut(duration: 0.2)) { picture = found }
        }
    }
}

/// One plan, as large as the phone allows.
struct ScanView: View {
    let sync: Sync
    /// As it was when it was opened. The list may have heard something newer.
    let scan: Scan

    @State private var picture: UIImage?
    @State private var isMissing = false
    @State private var isRenaming = false
    @State private var asksToDelete = false
    @State private var trouble: String?
    @GestureState private var pinch = 1.0
    @GestureState private var anchor = UnitPoint.center
    @Environment(\.dismiss) private var dismiss

    private var now: Scan { sync.scans?.first { $0.id == scan.id } ?? scan }

    var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            if let picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .clipShape(.rect(cornerRadius: 4))
                    .shadow(color: .black.opacity(0.5), radius: 17, y: 18)
                    .scaleEffect(max(1, pinch), anchor: anchor)
                    .animation(.spring(duration: 0.3), value: pinch)
                    .gesture(
                        MagnifyGesture()
                            .updating($pinch) { value, pinch, _ in pinch = value.magnification }
                            .updating($anchor) { value, anchor, _ in anchor = value.startAnchor }
                    )
                    .accessibilityLabel("Planritning, \(now.title)")
                    .transition(.opacity.combined(with: .offset(y: 16)))
            } else if isMissing {
                Text("Planen gick inte att hämta. Försök igen när du har nät.")
                    .foregroundStyle(Color.ritbySoft)
                    .multilineTextAlignment(.center)
            } else {
                ProgressView().tint(Color.ritbySoft)
            }
            Spacer(minLength: 0)
            Text("Skickad \(When.words(for: now.sentAt, withTime: true).lowercased())")
                .font(.subheadline)
                .foregroundStyle(Color.ritbySoft)
        }
        .padding(EdgeInsets(top: 8, leading: 26, bottom: 16, trailing: 26))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { RitbyGround() }
        .navigationTitle(now.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Mer", systemImage: "ellipsis") {
                    if let picture {
                        ShareLink(item: Image(uiImage: picture), preview: SharePreview(now.title, image: Image(uiImage: picture)))
                    }
                    Button("Byt adress", systemImage: "pencil") { isRenaming = true }
                    Link(destination: sync.scansPage) { Label("Öppna Skannare på webben", systemImage: "safari") }
                    if now.canDelete {
                        Button("Ta bort", systemImage: "trash", role: .destructive) { asksToDelete = true }
                    }
                }
            }
        }
        .task(id: now.sheet) {
            let found = await sync.picture(now.sheet).flatMap(UIImage.init(data:))
            withAnimation(.spring(duration: 0.4)) {
                if let found { picture = found }
                isMissing = found == nil && picture == nil
            }
        }
        .sheet(isPresented: $isRenaming) {
            AddressView(address: now.name ?? "", near: nil) { name in
                attempt { try await sync.rename(now, to: name.isEmpty ? nil : name) }
            }
        }
        .confirmationDialog("Ta bort \(now.title)?", isPresented: $asksToDelete, titleVisibility: .visible) {
            Button("Ta bort", role: .destructive) {
                attempt {
                    try await sync.delete(now)
                    dismiss()
                }
            }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text("Den försvinner på kontoret också.")
        }
        .alert(trouble ?? "", isPresented: Binding { trouble != nil } set: { if !$0 { trouble = nil } }) { Button("OK") {} }
    }

    private func attempt(_ what: @escaping () async throws -> Void) {
        Task {
            do { try await what() } catch { trouble = error.words }
        }
    }
}
