import SwiftUI

/// The new plan and the old drawing it was made from. Where the two lie the same, the light lies over the paper and follows the
/// finger: above it is the new one, under it the old. Otherwise they lie beside each other, and one goes from one to the other.
struct ComparePlan: View {
    let after: UIImage
    /// Nil until it has come.
    var before: UIImage?
    var liesTheSame = false

    var body: some View {
        if liesTheSame, let before {
            UnderTheLight(old: before, new: after)
        } else {
            BesideEachOther(old: before, new: after)
        }
    }
}

private struct UnderTheLight: View {
    let old: UIImage
    let new: UIImage
    /// How far down the light is.
    @State private var part = 1.0
    /// Where it was when the finger came.
    @State private var from: Double?
    @State private var high = 1.0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        OldAndNew(old: old, new: new, part: part)
            .overlay(alignment: .topTrailing) { grip }
            .contentShape(Rectangle())
            .onGeometryChange(for: Double.self) { $0.size.height } action: { high = max($0, 1) }
            .gesture(DragGesture(minimumDistance: 4).onChanged(follow).onEnded { _ in from = nil })
            .sensoryFeedback(Feel.passes, trigger: part == 0 || part == 1)
            .task {
                // It goes up by itself, once, so that one sees that there is something under it.
                withAnimation(reducesMotion ? nil : .spring(duration: 0.9, bounce: 0.1).delay(0.15)) { part = 0.5 }
            }
            .accessibilityElement()
            .accessibilityLabel("Den nya ritningen och den gamla")
            .accessibilityValue("\(Int((part * 100).rounded())) procent av den nya")
            .accessibilityAdjustableAction { part = min(1, max(0, part + ($0 == .increment ? 0.25 : -0.25))) }
    }

    /// The light moves as much as the finger does, wherever on the paper it is put.
    private func follow(_ drag: DragGesture.Value) {
        let start = from ?? part
        from = start
        part = min(1, max(0, start + drag.translation.height / high))
    }

    /// Something to take hold of, half outside the paper so that little of the plan is under it.
    private var grip: some View {
        Image(systemName: "chevron.up.chevron.down")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Color.ritbyBronze, in: Circle())
            .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
            .offset(x: 22, y: high * part - 22)
            .accessibilityHidden(true)
    }
}

private struct BesideEachOther: View {
    private enum Side: String, Identifiable {
        case new = "Den nya", old = "Den gamla"
        var id: Self { self }
    }

    let old: UIImage?
    let new: UIImage
    @State private var shown: Side? = .new
    @State private var table = PaperTable()

    var body: some View {
        FloorPapers(floors: [Side.new, .old], shown: $shown, name: \.rawValue) { side in
            paper(side == .new ? new : old)
                .canComeCloser(side, picture: side == .new ? new : old, on: table)
                .accessibilityElement()
                .accessibilityLabel(side.rawValue)
        }
        .scrollDisabled(table.held != nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .holdsPapers(table)
    }

    @ViewBuilder private func paper(_ picture: UIImage?) -> some View {
        if let picture {
            Image(uiImage: picture)
                .resizable()
                .scaledToFit()
                .background { GeometryReader { PaperFace(wide: $0.size.width) } }
        } else {
            ProgressView().tint(Color.ritbySoft).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The plan and the drawing it was made from, over the page. One pulls it down to put it away.
struct ComparePage: View {
    let workspace: Workspace
    let plan: Plan
    @State private var after: UIImage?
    @State private var before: UIImage?
    @State private var isWaiting = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                if let after {
                    ComparePlan(after: after, before: before)
                } else {
                    ProgressView().tint(Color.ritbySoft)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, 16)
            .safeAreaInset(edge: .bottom) {
                if isWaiting { Text(Outbox.noNetwork).font(.subheadline).foregroundStyle(Color.ritbySoft).padding(.bottom, 16) }
            }
            .background { RitbyGround() }
            .navigationTitle(plan.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Stäng", systemImage: "xmark") { dismiss() } } }
        }
        .tint(Color.ritbyInk)
        .preferredColorScheme(.dark)
        .task {
            while !Task.isCancelled, after == nil || before == nil {
                if after == nil { after = await workspace.library.largeSheet(of: plan, office: workspace.sync.office, logo: workspace.logo.faces) }
                if before == nil, let data = await workspace.library.original(of: plan) { before = await PlanFile.unpacked(data) }
                isWaiting = after == nil || before == nil
                if isWaiting { try? await Task.sleep(for: .seconds(6)) }
            }
        }
    }
}
