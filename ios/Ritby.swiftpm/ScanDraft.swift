import Foundation

/// The scan so far. It lies on the phone's disk while somebody walks through the home, so that a dead battery or a crash costs
/// seconds and not the whole visit. When the scan is finished it is taken away; what is still there the next time the app
/// starts becomes a waiting scan like any other.
nonisolated struct ScanDraft: Codable, Equatable {
    var version = 1
    /// When the scan was begun. The oldest comes first when there are several.
    var begun = Date.now
    /// One for each floor, the lowest first. Nearly always one.
    var floors: [ScanPlan]
    /// All the ground RoomPlan saw of each of them, in as many pieces as it came. A plan holds only the first piece.
    var surfaces: [[[PlanPoint]]]?
    /// Which of them the scan began on.
    var began = 0
    /// The address, as far as it is known.
    var name: String?
    /// Which house and which floor it is (`House.Label.Place`), when it is one more floor of a home.
    var beside: Data?

    /// Seconds. A home is walked in minutes, so ten of them is one wall or two.
    static let pause = 10.0
    /// Fewer walls than this is somebody who opened the camera and thought better of it. Not a home to be asked about.
    static let leastWalls = 3

    /// What there is to write, one of each for every floor.
    struct Seen {
        var plans: [ScanPlan]
        var surfaces: [[[PlanPoint]]]?
        var began = 0
    }

    var isWorthKeeping: Bool { floors.contains { $0.walls.count >= Self.leastWalls } }
}

/// Writes the draft of one scan. One for each scan, on the main actor, where RoomPlan's news arrive. What takes time is done
/// elsewhere: `saw` is given a way to make the plans, and it is only used when it is time to write.
final class DraftKeeper {
    /// Goes along with what is written next.
    var name: String?
    var beside: Data?

    private let folder: DraftFolder
    private let id = UUID()
    private let begun = Date.now
    private let pause: Double
    private var tried: ContinuousClock.Instant?
    private var written: ScanDraft?
    private var writing: Task<Void, Never>?
    private var isEnded = false

    init(in folder: DraftFolder = .onThisPhone, pause: Double = ScanDraft.pause) {
        (self.folder, self.pause) = (folder, pause)
    }

    /// Called as often as RoomPlan has something new.
    func saw(_ floors: @escaping @MainActor () async -> ScanDraft.Seen) {
        // One at a time: a slow disk is not given more to do.
        guard !isEnded, writing == nil else { return }
        if let tried, tried.duration(to: .now) < .seconds(pause) { return }
        tried = .now
        writing = Task { [folder, id] in
            defer { writing = nil }
            let seen = await floors()
            let draft = ScanDraft(begun: begun, floors: seen.plans, surfaces: seen.surfaces, began: seen.began, name: name, beside: beside)
            guard draft.isWorthKeeping, draft != written else { return }
            if await folder.write(draft, of: id) { written = draft }
        }
    }

    /// The app may be closed any moment now, so this is written whenever the last one was, and after one that is being written. It is on
    /// the disk when this comes back.
    func sawLast(_ floors: @escaping @MainActor () async -> ScanDraft.Seen) async {
        await writing?.value
        tried = nil
        saw(floors)
        await writing?.value
    }

    /// The finished scan is safe on the disk, or somebody has said that it is to be thrown away. Never before that.
    func end() async {
        isEnded = true
        await folder.end(id)
    }
}

/// Where the drafts lie: beside the scans that wait to be sent, in files of the same kind. They are written whole or not at all,
/// and iOS keeps them locked until the phone has been unlocked once, as it does with everything the app writes.
actor DraftFolder {
    static let onThisPhone = DraftFolder()

    private let folder: URL
    /// Begun since the app started, so not left over from anything.
    private var ofToday: Set<UUID> = []
    /// Over. A draft that was on its way when the scan ended must not come back.
    private var ended: Set<UUID> = []

    init(folder: URL = .applicationSupportDirectory.appending(path: "Utkast")) {
        self.folder = folder
    }

    @discardableResult
    func write(_ draft: ScanDraft, of scan: UUID) -> Bool {
        guard !ended.contains(scan) else { return false }
        ofToday.insert(scan)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(draft).write(to: place(of: scan), options: .atomic)
            return true
        } catch {
            // On a full phone the scan goes on without a net. It is tried again in a while, and the one before is still there.
            return false
        }
    }

    func end(_ scan: UUID) {
        ended.insert(scan)
        try? FileManager.default.removeItem(at: place(of: scan))
    }

    /// From scans that were never finished, before the app was started.
    func leftOvers() -> [(id: UUID, draft: ScanDraft)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file in
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), !ofToday.contains(id),
                  // Not to be read just now. It may be the next time.
                  let data = try? Data(contentsOf: file)
            else { return nil }
            guard let draft = try? JSONDecoder().decode(ScanDraft.self, from: data), draft.isWorthKeeping else {
                end(id)
                return nil
            }
            return (id, draft)
        }.sorted { $0.draft.begun < $1.draft.begun }
    }

    private func place(of scan: UUID) -> URL { folder.appending(path: "\(scan).json") }
}

extension Sync {
    /// Once, when the app starts. What was left of a scan is put among those that wait, marked partial, and lies there as if it
    /// had just been finished: nothing is sent before somebody has looked at it. The draft is gone only when that is done, so
    /// it cannot be lost on the way. A scan of one more floor comes back to the house it was begun for.
    func keepLeftOvers(from drafts: DraftFolder = .onThisPhone) async {
        for (id, draft) in await drafts.leftOvers() {
            // The app has just been started, and the queue may not have been looked at yet.
            await count()
            let place = draft.beside.flatMap { try? JSONDecoder().decode(House.Label.Place.self, from: $0) }
            let others = queue.compactMap(\.label).filter { $0.house.run == place?.run }
            let known = House.all(of: others).first ?? House(run: place?.run ?? House.newRun(), floors: [])
            var house = known
            let labels = house.take(House.levels(of: draft.floors.count, began: draft.began, at: place?.level ?? House.entrance), among: others)
            var files: [String] = []
            for (index, label) in labels.enumerated() {
                let grounds = draft.surfaces.flatMap { $0.indices.contains(index) && !$0[index].isEmpty ? $0[index] : nil }
                let sheet = SheetPlan(draft.floors[index], floors: grounds)
                let isAlone = place == nil && labels.count == 1
                guard let file = try? await keep(scan: sheet.jsonData(), roomPlan: nil, name: draft.name, label: isAlone ? nil : label, isPartial: true) else { break }
                // The app was closed between the two steps the last time, so it is there already.
                let scan = queue.first { $0.file == file }?.scan
                if let before = queue.first(where: { $0.file != file && !files.contains($0.file) && $0.isPartial && $0.scan == scan }) {
                    await discard(file)
                    files.append(before.file)
                } else {
                    files.append(file)
                }
            }
            // No room on the phone for all of it: the draft stays, and the rest comes the next time the app starts.
            guard files.count == draft.floors.count else { continue }
            for (level, _) in house.renamed(since: known) {
                for scan in queue where scan.label?.house == .init(run: house.run, level: level) && scan.label?.part == nil {
                    try? await label(scan.file, house.label(of: level))
                }
            }
            await drafts.end(id)
        }
    }
}
