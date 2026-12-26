import Foundation
import Observation

/// One floor of the finished scan while one stands and looks at it. It is on the phone's disk from the moment it is shown, and every
/// change to it is written there at once.
@Observable
final class HomeInHand: Identifiable {
    /// What the queue calls it.
    let file: String
    var id: String { file }
    /// Which floor it is (`House`), and which part of it when it has more than one sheet.
    var level: Int
    let part: Int?
    /// The sheet as it is, and as it has been.
    var steps: SheetSteps {
        didSet {
            guard steps.now != oldValue.now else { return }
            facts = Self.facts(of: steps.now, height: facts.height)
            write()
        }
    }
    private(set) var facts: HomeFacts
    /// Why the scan ended, if nobody pressed "Klar".
    let end: ScanEnd?
    /// Something to look at before it is sent. It goes when it has been seen to.
    private(set) var note: String?
    /// To share by hand.
    let shared: [URL]
    /// Thrown away. From then on nothing more is written about it, and nothing is left to share.
    var isThrown = false { didSet { if isThrown { for file in shared { try? FileManager.default.removeItem(at: file) } } } }

    @ObservationIgnored private let sync: Sync

    init(
        file: String, sheet: SheetPlan, level: Int = House.entrance, part: Int? = nil, height: Double? = nil, end: ScanEnd? = nil, note: String? = nil,
        shared: [URL] = [], sync: Sync
    ) {
        (self.file, self.level, self.part, self.end, self.note) = (file, level, part, end, note)
        (steps, self.shared, self.sync) = (SheetSteps(sheet), shared, sync)
        facts = Self.facts(of: sheet, height: height)
        share()
    }

    func say(_ words: String) { note = words }

    /// "Vrid", a quarter turn for each press.
    func turn() {
        steps.take(steps.now.moved { FloorTurn.quarterTurned($0) })
        note = nil
    }

    private static func facts(of sheet: SheetPlan, height: Double?) -> HomeFacts {
        HomeFacts(rooms: sheet.scan.rooms.map(\.name), area: HomeFacts.area(of: sheet.floors, in: sheet.scan), height: height)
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
