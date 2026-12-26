import Foundation

/// The list as it was last time, and the pictures that have been looked at, on the phone's disk: the plans are there without a
/// network too, and at once when the app is opened. It lies where the system may take it when the phone is full, for all of it can
/// be fetched again. When somebody signs out it goes with the login.
actor KeptPlans {
    /// Small ones in the list, and sheets that have been opened. The oldest go first.
    private static let most = (small: 600, large: 40)

    private let folder: URL
    /// The names of the pictures' files, the one that was used last at the end. The files' own dates would need a reason in
    /// PrivacyInfo.xcprivacy.
    private var pictures: [String]?

    init(folder: URL = .cachesDirectory.appending(path: "Planritningar")) { self.folder = folder }

    // MARK: - The list

    /// A plan as it is written. What was scanned here is written whole, so that this phone still can draw it.
    private nonisolated struct Kept: Codable {
        nonisolated struct Own: Codable { var file: String, scan: SheetPlan, isPartial: Bool }
        var id: Int, filePath: String?, address: String?, floor: String?, createdAt: Date
        var isScan: Bool, isFinished: Bool, isBegun: Bool, originalId: Int?, canDelete: Bool, thumb: String, sheet: String
        var own: Own?

        init(_ plan: Plan) {
            (id, filePath, address, floor, createdAt) = (plan.id, plan.filePath, plan.address, plan.floor, plan.createdAt)
            (isScan, isFinished, isBegun, originalId, canDelete) = (plan.isScan, plan.isFinished, plan.isBegun, plan.originalId, plan.canDelete)
            (thumb, sheet) = (plan.thumb, plan.sheet)
            own = plan.drawing.map { Own(file: $0.file, scan: $0.sheet, isPartial: $0.isPartial) }
        }

        var plan: Plan {
            Plan(
                id: id, filePath: filePath, address: address, floor: floor, createdAt: createdAt, isScan: isScan, isFinished: isFinished,
                isBegun: isBegun, originalId: originalId, canDelete: canDelete, thumb: thumb, sheet: sheet,
                own: own.map { Outbox.Waiting(file: $0.file, name: address, sheet: $0.scan, isPartial: $0.isPartial, isSaved: true, asks: false) }
            )
        }
    }

    /// Empty the first time.
    func plans() -> [Plan] {
        guard let data = try? Data(contentsOf: place("lista.json")) else { return [] }
        return ((try? JSONDecoder().decode([Kept].self, from: data)) ?? []).map(\.plan)
    }

    /// Only what the office has. What waits to be sent lies safe in `Outbox`.
    func keep(_ plans: [Plan]) {
        guard let data = try? JSONEncoder().encode(plans.filter { !$0.isOnItsWay }.map(Kept.init)) else { return }
        write(data, "lista.json")
    }

    // MARK: - The pictures

    func picture(_ address: String) -> Data? {
        guard let name = Self.name(of: address), let data = try? Data(contentsOf: place(name)) else { return nil }
        // Written down the next time something is kept: here it would only cost time.
        var all = known()
        all.removeAll { $0 == name }
        pictures = all + [name]
        return data
    }

    func keep(_ picture: Data, as address: String) {
        guard let name = Self.name(of: address) else { return }
        var all = known().filter { $0 != name } + [name]
        for (isSmall, most) in [(true, Self.most.small), (false, Self.most.large)] {
            for old in all.filter({ $0.contains("thumb") == isSmall }).dropLast(most) {
                try? FileManager.default.removeItem(at: place(old))
                all.removeAll { $0 == old }
            }
        }
        write(picture, name)
        pictures = all
        if let names = try? JSONEncoder().encode(all) { write(names, "bilder.json") }
    }

    /// Everything, when the login is gone.
    func forget() {
        pictures = nil
        try? FileManager.default.removeItem(at: folder)
    }

    /// Only an address with a version in it is always the same picture.
    private static func name(of address: String) -> String? {
        guard address.contains("&v=") else { return nil }
        return String(address.map { $0.isLetter || $0.isNumber ? $0 : "-" })
    }

    private func known() -> [String] {
        pictures ?? (try? JSONDecoder().decode([String].self, from: Data(contentsOf: place("bilder.json")))) ?? []
    }

    private func place(_ name: String) -> URL { folder.appending(path: name) }
    private func write(_ data: Data, _ name: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: place(name), options: .atomic)
    }
}
