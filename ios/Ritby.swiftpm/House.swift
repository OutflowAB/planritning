import Foundation

/// The floors of one home that is scanned floor by floor. They are held together by `run`, which the first floor gets and the
/// others take over, and each has a level that is the same whatever is scanned later: the entrance floor is 50, the one above
/// it 51 and the cellar 49. The web keeps both in the name of the plan's file (lib/floor-groups.ts), so neither can be changed
/// for a floor that has been sent. A flat is a house with one floor, for another may be added on another day.
nonisolated struct House: Codable, Equatable, Identifiable {
    nonisolated struct Floor: Codable, Equatable, Identifiable {
        var level: Int
        /// What the person has written. It wins over every name that follows from which floors there are.
        var ownName: String?
        var id: Int { level }
    }

    /// The two that stand on the button "En våning till".
    nonisolated enum Way: String, Codable, CaseIterable {
        case up, down
        var words: String { self == .up ? "En trappa upp" : "En trappa ner" }
        fileprivate var step: Int { self == .up ? 1 : -1 }
    }

    /// Twelve characters from 0123456789abcdef.
    let run: String
    /// The lowest first. Never two with the same level.
    private(set) var floors: [Floor]
    var id: String { run }

    static let entrance = 50
    /// The web takes 0 to 98 (`NOT_COUNTED` in lib/floor-groups.ts is 99).
    static let levels = 0...98
    /// The web cuts a longer one (`FLOOR_LABEL_MAX_LENGTH` in lib/image-label.ts). It counts as JavaScript does, in UTF-16.
    static let longestName = 40
    /// To choose from when somebody taps the name of a floor. The same as in the web's drawing tool. "Entréplan" is not one of them:
    /// it says which floor one comes in on, and the others are counted from there (`entrance(is:)`).
    static let usualNames = ["Övervåning", "Vind", "Souterräng", "Källare"]

    init(run: String = House.newRun(), floors: [Floor] = [Floor(level: House.entrance)]) {
        self.run = run
        self.floors = []
        for floor in floors where !has(floor.level) && Self.levels.contains(floor.level) {
            self.floors.append(Floor(level: floor.level, ownName: floor.ownName.flatMap(Self.tidy)))
        }
        self.floors.sort { $0.level < $1.level }
    }

    static func newRun() -> String { String(UUID().uuidString.lowercased().replacing("-", with: "").prefix(12)) }

    func has(_ level: Int) -> Bool { floors.contains { $0.level == level } }

    // MARK: More floors, and fewer

    /// The level one comes to by going that way: past the floors that are there already, for after the upper floor
    /// "En trappa ner" means the cellar. Nil when there is no more to give.
    func level(_ way: Way, from level: Int) -> Int? {
        var next = level + way.step
        while has(next) { next += way.step }
        return Self.levels.contains(next) ? next : nil
    }

    mutating func add(_ level: Int) {
        guard !has(level), Self.levels.contains(level) else { return }
        floors.append(Floor(level: level))
        floors.sort { $0.level < $1.level }
    }

    mutating func remove(_ level: Int) { floors.removeAll { $0.level == level } }

    /// The levels of a scan that went up or down the stairs (`StoreySplit`), the lowest first. `level` is the one that was to be
    /// scanned, and `began` which of the storeys the scan began on. Look with `has` before adding them: a level that is there
    /// already means that the scan was started before the stairs, or that the person walked back to a floor that is done.
    static func levels(of storeys: Int, began: Int, at level: Int) -> [Int] {
        (0..<storeys).map { level + $0 - began }
    }

    /// The levels if the scan was started a floor too early, before one had gone up or down the stairs. Nil when the scan does
    /// not go that way. Which of the two is right is seen by `FloorTurn.isSameFloor`.
    static func levels(of storeys: Int, began: Int, startedTooEarlyFor level: Int, going way: Way) -> [Int]? {
        let from = began + way.step
        return (0..<storeys).contains(from) ? levels(of: storeys, began: from, at: level) : nil
    }

    /// For somebody who began upstairs: this is the floor one comes in on. Only before any floor has been sent.
    mutating func entrance(is level: Int) -> Bool {
        let step = Self.entrance - level
        guard has(level), floors.allSatisfy({ Self.levels.contains($0.level + step) }) else { return false }
        for index in floors.indices { floors[index].level += step }
        return true
    }

    // MARK: Names

    /// What the floor is called. It follows from which floors there are, so it can change when another is added: "Övervåning"
    /// is "Plan 2" when there is a Plan 3.
    func name(of level: Int) -> String {
        if let own = floors.first(where: { $0.level == level })?.ownName { return own }
        return Self.name(of: level, highest: max(level, floors.last?.level ?? level), lowest: min(level, floors.first?.level ?? level))
    }

    /// The name to write on the sheet and to send. Nil for a home with one floor that nobody has named, for there it says nothing.
    func shownName(of level: Int) -> String? {
        guard let floor = floors.first(where: { $0.level == level }) else { return nil }
        return floors.count > 1 ? name(of: level) : floor.ownName
    }

    /// Nothing, or only spaces, gives back the name that follows from the floors.
    mutating func rename(_ level: Int, to name: String?) {
        guard let index = floors.firstIndex(where: { $0.level == level }) else { return }
        floors[index].ownName = name.flatMap(Self.tidy)
    }

    /// The floors whose name on the sheet is another than in `before`, with the new one. Those that wait on the phone are written
    /// again, and those that have been sent get a PATCH with `floor`.
    func renamed(since before: House) -> [(level: Int, name: String?)] {
        floors.filter { before.has($0.level) && before.shownName(of: $0.level) != shownName(of: $0.level) }
            .map { ($0.level, shownName(of: $0.level)) }
    }

    private static func name(of level: Int, highest: Int, lowest: Int) -> String {
        if level == entrance { return "Entréplan" }
        if level > entrance { return highest == entrance + 1 ? "Övervåning" : "Plan \(level - entrance + 1)" }
        switch entrance - lowest {
        case 1: return "Källare"
        case 2: return level == entrance - 1 ? "Källare" : "Nedre källare"
        default: return "Källare \(entrance - level)"
        }
    }

    /// Every name the app itself may have given this level, in one house or another.
    private static func given(_ level: Int) -> Set<String> {
        Set((1...4).map { name(of: level, highest: max(level, entrance + $0), lowest: min(level, entrance - $0)) })
    }

    /// The same as the web does with it.
    private static func tidy(_ name: String) -> String? {
        let words = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var short = words
        while short.utf16.count > longestName { short.removeLast() }
        return short.isEmpty ? nil : short
    }

    // MARK: In the request

    /// What a floor's request carries, beside `scan` and `name`. The queue's file is the request, so this is also what a house is
    /// put together from when the app is opened again.
    nonisolated struct Label: Codable, Equatable {
        nonisolated struct Place: Codable, Equatable, Hashable {
            var run: String
            var level: Int
        }

        var floor: String?
        var house: Place
        /// Only for the phone: the person wrote the name. The web does not look at it.
        var isOwnFloor: Bool?

        /// 2 for "Källare, del 2". It stands in the name and nowhere else, so that it is known also when it comes from the web.
        var part: Int? {
            floor?.wholeMatch(of: /(?:.*, d|D)el ([2-9]\d?)/).flatMap { Int($0.1) }
        }
    }

    func label(of level: Int) -> Label {
        let isOwn = floors.first { $0.level == level }?.ownName != nil
        return Label(floor: shownName(of: level), house: .init(run: run, level: level), isOwnFloor: isOwn ? true : nil)
    }

    /// "Spara för sig": a part of a floor that did not fit on its sheet. It gets one of its own beside it in the same house, with
    /// the same level, and is called "Källare, del 2". The house does not count it as a floor.
    func label(ofPart number: Int, of level: Int) -> Label {
        let part = "del \(number)"
        guard var name = shownName(of: level) else { return Label(floor: "Del \(number)", house: .init(run: run, level: level), isOwnFloor: true) }
        while name.utf16.count + part.utf16.count + 2 > Self.longestName { name.removeLast() }
        return Label(floor: "\(name), \(part)", house: .init(run: run, level: level), isOwnFloor: true)
    }

    /// Some new sheets come into the house, and this is what they are called. A level that has a sheet already gets another beside
    /// it, "Entréplan, del 2", so that nothing takes the place of anything. `labels` are all that the house has.
    mutating func take(_ levels: [Int], among labels: [Label]) -> [Label] {
        let isThere = levels.map { level in labels.contains { $0.house == .init(run: run, level: level) } }
        for level in levels { add(level) }
        return zip(levels, isThere).map { level, isThere in
            guard isThere else { return label(of: level) }
            let parts = labels.filter { $0.house == .init(run: run, level: level) }.compactMap(\.part)
            return label(ofPart: (parts.max() ?? 1) + 1, of: level)
        }
    }

    /// The houses of some floors, in the order they come. Also for floors from the web, which do not say who wrote the name: then
    /// it is the person's unless it is one the app gives that level by itself.
    static func all(of labels: [Label]) -> [House] {
        var runs: [String] = []
        let floors = Dictionary(grouping: labels, by: \.house.run)
        for label in labels where !runs.contains(label.house.run) { runs.append(label.house.run) }
        return runs.map { run in
            // A part only stands for its floor when that is not here itself.
            let (whole, parts) = (floors[run]!.filter { $0.part == nil }, floors[run]!.filter { $0.part != nil })
            return House(run: run, floors: whole.map { label in
                let isOwn = label.isOwnFloor ?? !(label.floor.map(given(label.house.level).contains) ?? true)
                return Floor(level: label.house.level, ownName: isOwn ? label.floor : nil)
            } + parts.map { Floor(level: $0.house.level) })
        }
    }
}
