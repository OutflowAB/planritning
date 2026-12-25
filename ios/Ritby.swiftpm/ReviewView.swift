import SwiftUI

/// A plan that has just been drawn: the old drawing becomes the new one before one's eyes, and then there is "Godkänn", or "Rita om
/// igen" with what is to be different. It lies in the navigation of whoever shows it, and looks up in `redraws` how far its
/// floor has come.
struct ReviewView: View {
    let workspace: Workspace
    let house: Redraws.House.ID
    let floor: Redraws.Floor.ID
    /// It is approved: on to the next floor, or away with its paper to its place among the plans.
    let onApproved: (Landing.Paper) -> Void
    /// It is sent back, and is drawn again.
    let onSentBack: () -> Void

    var body: some View {
        // Every floor is looked at from the beginning.
        Review(workspace: workspace, house: house, floor: floor, onApproved: onApproved, onSentBack: onSentBack).id(floor)
    }
}

private struct Review: View {
    let workspace: Workspace
    let house: Redraws.House.ID
    let floor: Redraws.Floor.ID
    let onApproved: (Landing.Paper) -> Void
    let onSentBack: () -> Void

    /// What is looked at. Kept here, for it is no longer to be looked at in `redraws` once it is approved.
    @State private var plan: Drawn?
    @State private var new: UIImage?
    @State private var old: UIImage?
    /// The old one is laid out as the new one is.
    @State private var liesTheSame = false
    /// The new one has come forth.
    @State private var isThere = false
    @State private var isWaiting = false
    @State private var isComparing = false
    @State private var isSendingBack = false
    @State private var isAnswered = false
    @State private var place = CGRect.zero
    @State private var table = PaperTable()

    /// Those that have been seen to come forth. It is only new once.
    private static var seen: Set<Int> = []

    private var redraws: Redraws { workspace.redraws }
    private var home: Redraws.House? { redraws.houses.first { $0.id == house } }

    var body: some View {
        ZStack {
            if isComparing, let new, let old {
                ComparePlan(after: new, before: old, liesTheSame: liesTheSame)
                    .padding(.horizontal, liesTheSame ? 26 : 0)
            } else {
                paper
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place = $0 }
                    .padding(.horizontal, 26)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 6)
        .animation(Motion.says, value: isComparing)
        .holdsPapers(table)
        .safeAreaInset(edge: .bottom, spacing: 0) { under }
        .background { RitbyGround() }
        .navigationTitle(home?.address ?? "Den nya ritningen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if old != nil, isThere {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isComparing ? "Klar" : "Jämför") {
                        table.putBack()
                        isComparing.toggle()
                    }
                }
            }
        }
        .sheet(isPresented: $isSendingBack) {
            WhatIsWrong { comment in
                try await redraws.drawAgain(floor, comment: comment)
                isAnswered = true
                onSentBack()
            }
        }
        .task { await fetch() }
    }

    @ViewBuilder private var paper: some View {
        if let new, isThere || old == nil {
            Image(uiImage: new)
                .resizable()
                .scaledToFit()
                .background { GeometryReader { PaperFace(wide: $0.size.width) } }
                .canComeCloser(floor, picture: new, on: table)
                .accessibilityElement()
                .accessibilityLabel("Den nya ritningen")
                .onAppear { isThere = true }
        } else if let new, let old {
            BecomesNew(old: old, new: new, liesTheSame: liesTheSame) { isThere = true }
                .accessibilityElement()
                .accessibilityLabel("Den nya ritningen")
        } else if let old {
            Image(uiImage: old)
                .resizable()
                .scaledToFit()
                .background { GeometryReader { PaperFace(wide: $0.size.width) } }
                .accessibilityElement()
                .accessibilityLabel("Den gamla ritningen")
        } else {
            Color.clear.aspectRatio(PlanSheet.shape, contentMode: .fit)
        }
    }

    private var under: some View {
        VStack(spacing: 0) {
            Text(says)
                .font(.body)
                .foregroundStyle(Color.ritbySoft)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 28)
                .contentTransition(.opacity)
                .animation(Motion.says, value: says)
                .opacity(table.isClose ? 0 : 1)
                .animation(Motion.says, value: table.isClose)
                .padding(.bottom, 18)
            // There from the moment the plan is, also while it comes forth.
            Button("Godkänn", action: approve).buttonStyle(.ritbyMain)
            Button("Rita om igen") { isSendingBack = true }
                .buttonStyle(.ritbyWords)
                .padding(.top, 6)
                // Its words lie right on the page, where a paper held close now is.
                .opacity(table.isClose ? 0 : 1)
                .animation(Motion.says, value: table.isClose)
        }
        .disabled(new == nil || isAnswered)
        .padding(EdgeInsets(top: 18, leading: 26, bottom: 16, trailing: 26))
    }

    private var says: String {
        if new == nil { return isWaiting ? Outbox.noNetwork : "Hämtar den nya ritningen" }
        if isComparing { return liesTheSame ? "Dra ljuset upp och ner." : "Svep mellan den nya och den gamla." }
        let ask = "Stämmer väggar, dörrar och rum?"
        guard let home, home.floors.count > 1, let place = home.floors.firstIndex(where: { $0.id == floor }) else { return ask }
        return "Våning \(place + 1) av \(home.floors.count). Stämmer den?"
    }

    private func fetch() async {
        guard plan == nil, case .ready(let plan)? = home?.floors.first(where: { $0.id == floor })?.step else { return }
        self.plan = plan
        isThere = Self.seen.contains(plan.id)
        if let before = redraws.before(of: floor), let picture = await PlanFile.unpacked(before) {
            (old, liesTheSame) = (picture, true)
        } else if let picture = redraws.picture(of: floor) {
            old = await PlanFile.unpacked(picture)
        }
        while !Task.isCancelled {
            if let data = await redraws.sheet(of: plan), let sheet = await PlanFile.unpacked(data) {
                new = sheet
                Self.seen.insert(plan.id)
                AccessibilityNotification.Announcement("Den nya ritningen är klar").post()
                return
            }
            isWaiting = true
            try? await Task.sleep(for: .seconds(6))
        }
    }

    private func approve() {
        guard !isAnswered, let plan, let new else { return }
        isAnswered = true
        redraws.approve(floor)
        onApproved(Landing.Paper(plan, picture: new, from: place))
    }
}

/// What the next one is to do better. The most usual faults are there to press, and the rest is written.
private struct WhatIsWrong: View {
    let onSend: (String) async throws -> Void

    @State private var comment = ""
    @State private var isSending = false
    @State private var trouble: String?
    @FocusState private var isWriting: Bool
    @Environment(\.dismiss) private var dismiss

    /// The same as on the web.
    private static let usual = ["En vägg saknas", "En dörr är fel placerad", "Fönster saknas", "Rummen har fel proportioner"]

    var body: some View {
        NavigationStack {
            RitbyPage {
                TextField("Vad ska bli annorlunda?", text: $comment, prompt: .hint("Badrummet ska ha ett fönster."), axis: .vertical)
                    .lineLimit(2...5)
                    .focused($isWriting)
                    .padding(.vertical, 14)
                    .modifier(RitbyField(isActive: isWriting))
                VStack(spacing: 0) {
                    ForEach(Self.usual.filter { !comment.contains($0) }, id: \.self) { fault in
                        Button { comment = [written, "\(fault)."].filter { !$0.isEmpty }.joined(separator: " ") } label: {
                            Text(fault)
                                .font(.body)
                                .foregroundStyle(Color.ritbyInk)
                                .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(Color.ritbyGlass)
                    }
                }
                .padding(EdgeInsets(top: 8, leading: 18, bottom: 0, trailing: 18))
                Spacer(minLength: 0)
            }
            .safeAreaInset(edge: .bottom) {
                Button(isSending ? "Skickar" : "Rita om", action: send)
                    .buttonStyle(.ritbyMain)
                    .disabled(written.isEmpty || isSending)
                    .padding(EdgeInsets(top: 0, leading: 26, bottom: 12, trailing: 26))
            }
            .navigationTitle("Vad ska bli annorlunda?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } } }
        }
        .tint(Color.ritbyInk)
        .presentationDetents([.medium, .large])
        .presentationBackground { RitbyGround() }
        .interactiveDismissDisabled(isSending)
        .alert(trouble ?? "", isPresented: Binding { trouble != nil } set: { if !$0 { trouble = nil } }) { Button("OK") {} }
    }

    /// No longer than the web takes.
    private var written: String { String(comment.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000)) }

    private func send() {
        isSending = true
        Task {
            do {
                try await onSend(written)
                dismiss()
            } catch {
                trouble = error.words
            }
            isSending = false
        }
    }
}
