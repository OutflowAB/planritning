import Foundation
import Observation

/// The finished scan while one stands and looks at it. It is on the phone's disk from the moment it is shown, and every change to it
/// is written there at once.
@Observable
final class HomeInHand {
    /// What the queue calls it.
    let file: String
    /// The sheet as it is, and as it has been.
    var steps: SheetSteps {
        didSet {
            guard steps.now != oldValue.now else { return }
            facts = Self.facts(of: steps.now, height: facts.height)
            write()
        }
    }
    private(set) var facts: HomeFacts
    /// To share by hand.
    let shared: [URL]
    /// Thrown away. From then on nothing more is written about it.
    var isThrown = false

    @ObservationIgnored private let sync: Sync

    init(file: String, sheet: SheetPlan, height: Double?, shared: [URL], sync: Sync) {
        (self.file, steps, self.shared, self.sync) = (file, SheetSteps(sheet), shared, sync)
        facts = Self.facts(of: sheet, height: height)
        share()
    }

    private static func facts(of sheet: SheetPlan, height: Double?) -> HomeFacts {
        HomeFacts(rooms: sheet.scan.rooms.count, area: HomeFacts.area(of: sheet.floors, in: sheet.scan), height: height)
    }

    private func write() {
        guard !isThrown else { return }
        share()
        // As it is when its turn comes, so that the last one to be written is always the newest.
        Task { try? await sync.change(file, scan: steps.now.jsonData()) }
    }

    /// The file that the web imports is always the sheet as it is now.
    private func share() {
        if let plan = shared.first { try? steps.now.jsonData().write(to: plan, options: .atomic) }
    }

    /// Before it is sent, so that what is sent is what stands on the sheet, also if a change could not be written a moment ago.
    func settle(name: String?) async throws {
        try await sync.change(file, scan: steps.now.jsonData())
        try await sync.name(file, name)
    }
}
