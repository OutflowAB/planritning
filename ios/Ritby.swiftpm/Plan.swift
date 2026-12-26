import Foundation

/// One plan, whether it was scanned or drawn from an old drawing.
nonisolated struct Plan: Identifiable, Hashable {
    /// The office's number. Below zero for a scan that is saved here and has not reached the office yet.
    var id: Int
    /// Where the web keeps it. Nil from a web that does not tell, and then the drawing tool cannot open it.
    var filePath: String?
    var address: String?
    /// "Entréplan", when the office has said so.
    var floor: String?
    var createdAt: Date
    /// Started from a scan and not from an old drawing.
    var isScan: Bool
    /// Finished by the office. A scan is not until then.
    var isFinished: Bool
    /// Somebody has drawn on it and not finished yet.
    var isBegun: Bool
    /// The old drawing it was made from.
    var originalId: Int?
    var canDelete: Bool
    /// Addresses for `Library.picture`. They change with the plan. Empty for one that the office does not have.
    var thumb: String
    var sheet: String
    /// The scan itself, from "Spara" and for as long as the app is open: this phone draws it until the web's picture has come.
    var own: Outbox.Waiting?

    var isOnItsWay: Bool { id < 0 }
    /// "Bild 412" for one that nobody has given an address, as on the web.
    var title: String { address ?? (isOnItsWay ? "Utan adress" : "Bild \(id)") }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

nonisolated extension Plan {
    /// Saved, and not at the office yet. The time it was scanned comes first in its name.
    init(_ scan: Outbox.Waiting) {
        let time = Int(scan.file.prefix { $0.isNumber }) ?? 0
        self.init(
            id: -time, address: scan.name, floor: scan.label?.floor, createdAt: Date(timeIntervalSince1970: Double(time) / 1000), isScan: true,
            isFinished: false, isBegun: false, canDelete: true, thumb: "", sheet: "", own: scan
        )
    }

    init(_ scan: Scan) {
        self.init(
            id: scan.id, filePath: scan.filePath, address: scan.name, floor: scan.floor, createdAt: scan.sentAt, isScan: true,
            isFinished: scan.isSaved, isBegun: scan.isChanged && !scan.isSaved, canDelete: scan.canDelete, thumb: scan.thumb, sheet: scan.sheet
        )
    }

    init(_ row: ImageRow, mayDelete: Bool) {
        self.init(
            id: row.id, filePath: row.filePath, address: row.label, floor: row.floor, createdAt: Self.time(row.createdAt),
            isScan: row.filePath.hasPrefix("generated/blank-"), isFinished: row.savedAt != nil, isBegun: row.isBegun ?? false,
            originalId: row.sourceId, canDelete: mayDelete,
            thumb: ImageRow.address(of: row.id, .thumb, version: row.version), sheet: ImageRow.address(of: row.id, .full, version: row.version)
        )
    }

    /// The database writes six decimals, which the system's own reader does not take.
    private static func time(_ words: String) -> Date {
        (try? Date(words.replacing(/\.\d+/, with: ""), strategy: .iso8601)) ?? .distantPast
    }

    /// The house it is a floor of. One that has not reached the office yet says it itself.
    var group: FloorGroup? {
        filePath.flatMap(FloorGroup.init(filePath:)) ?? own?.label.map { FloorGroup(run: $0.house.run, position: $0.house.level, total: FloorGroup.notCounted) }
    }
}

nonisolated extension FloorGroup {
    /// What the web writes in place of `total` for a house whose floors come one by one.
    static let notCounted = 99

    /// Which house a floor belongs to stands in the name of its file (lib/floor-groups.ts).
    init?(filePath: String) {
        guard let name = filePath.firstMatch(of: /-g([0-9a-f]{12})-f(\d{1,3})-n(\d{1,3})\.[a-z0-9]+$/),
              let position = Int(name.2), let total = Int(name.3), total >= 2, position < total
        else { return nil }
        self.init(run: String(name.1), position: position, total: total)
    }
}

/// What lies as one in the list: a plan, or the floors of a house with the lowest first.
nonisolated struct Home: Identifiable, Hashable {
    var id: String
    var floors: [Plan]

    var address: String? { floors.lazy.compactMap(\.address).first }
    var title: String { address ?? floors[0].title }
    var createdAt: Date { floors.map(\.createdAt).max() ?? .distantPast }
    /// What the office does not have of it yet. A house is on its way until the last of its floors is there.
    var waiting: Outbox.Waiting? { floors.first(where: \.isOnItsWay)?.own }

    /// "Entréplan", or "Våning 2" when nobody has said what it is called. Nil for a home with one floor and no name for it.
    func name(of floor: Plan) -> String? {
        if let name = floor.floor { return name }
        guard floors.count > 1, let group = floor.group else { return nil }
        // Scanned floor by floor, a house has no count of its floors, and its entrance floor is number 50.
        let place = group.total == FloorGroup.notCounted ? floors.firstIndex { $0.id == floor.id } ?? 0 : group.position
        return "Våning \(place + 1)"
    }

    /// The homes of a list of plans, in the list's order. One that was scanned here keeps its name when it reaches the office, so
    /// that it stays where it is on the page.
    static func all(of plans: [Plan]) -> [Home] {
        var homes: [Home] = [], place: [String: Int] = [:]
        for plan in plans {
            guard let run = plan.group?.run else {
                homes.append(Home(id: plan.own?.file ?? "\(plan.id)", floors: [plan]))
                continue
            }
            if let known = place[run] {
                homes[known].floors.append(plan)
                homes[known].floors.sort { ($0.group?.position ?? 0, $0.id) < ($1.group?.position ?? 0, $1.id) }
            } else {
                place[run] = homes.count
                homes.append(Home(id: run, floors: [plan]))
            }
        }
        return homes
    }

    /// By address, floor or "Bild 412", whatever the letters look like: "ekvagen" finds Ekvägen.
    func matches(_ search: String) -> Bool {
        let search = search.trimmingCharacters(in: .whitespaces)
        return search.isEmpty || floors.contains { "\($0.title) \($0.floor ?? "") Bild \($0.id)".localizedStandardContains(search) }
    }
}

nonisolated extension Plan {
    /// The scan itself, for as long as nobody has changed it at the office. Then this phone draws the plan, with its rooms and its
    /// address: the web's picture of a scan has neither until somebody has finished it there.
    var drawing: Outbox.Waiting? { isFinished || isBegun ? nil : own }
}
