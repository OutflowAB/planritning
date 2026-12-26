import Foundation

/// Scans that have not reached the office. Each is one file with the whole request in it, named by the scan's own id:
/// it is there after the app has been closed, and sent twice it is still one plan. What it ends with says how far
/// it has come, so that also is there after the app has been closed.
actor Outbox {
    /// `later` without words: nothing is wrong, it is only too early to tell.
    enum Outcome { case empty, needsLogin(String), later(String?, after: Double) }

    private enum Step: String {
        /// Finished. Nobody has pressed "Spara" yet.
        case kept
        /// Saved, and on its way.
        case json
        /// Today's web has been asked to take it, and has not given an answer that can be trusted. It may be there.
        case asked
    }

    /// A scan that has not reached the office.
    nonisolated struct Waiting: Identifiable, Equatable {
        var file: String
        var name: String?
        var sheet: SheetPlan
        var scan: ScanPlan { sheet.scan }
        /// RoomPlan stopped before the whole home was scanned.
        var isPartial: Bool
        /// Somebody has looked at it and pressed "Spara". Until then it goes nowhere.
        var isSaved: Bool
        /// It may be at the office already, and only a person can tell.
        var asks: Bool
        /// Why it was not taken. Then it waits for the person and not for the network.
        var refusal: String?
        /// Which floor it is, and of which house. A home with one floor has none until it is saved, and then no name for the floor.
        var label: House.Label?
        /// The office that was signed in when it was made, by its own id. Nil when nobody was, or on a web that does not say.
        var office: String?
        var id: String { file }
    }

    /// What today's web was like when it was asked to take a scan. Lies beside the scan until the answer has come.
    private nonisolated struct Asked: Codable {
        /// The newest scan it had. What it has got since then may be this one.
        var newest: Int
        var at: Date
    }

    private let folder: URL
    /// Today's web may work on a scan for this long after it was asked. What it does not have by then it never got.
    private let patience: Double
    /// What the server refused, and why. It is tried again the next time the app starts.
    private var refused: [String: String] = [:]
    /// The plans at the office that the scans have become, by the scans' names here.
    private(set) var plans: [String: Int] = [:]
    /// Arrived, should the file itself not let itself be taken away.
    private var arrived: Set<String> = []
    /// Those that only a person can tell whether they have arrived.
    private var unsure: Set<String> = []
    private var underWay: String?

    init(folder: URL = .applicationSupportDirectory.appending(path: "Skickas"), patience: Double = 330) {
        (self.folder, self.patience) = (folder, patience)
    }

    /// As soon as the scan is finished. From here on it is safe. Returns what it is called, to follow it by.
    func keep(scan: Data, roomPlan: Data?, name: String?, label: House.Label? = nil, isPartial: Bool = false, office: String? = nil) throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The time comes first in the name, for the oldest to come first. The files' own dates would need
        // a reason in PrivacyInfo.xcprivacy.
        var time = Int(Date.now.timeIntervalSince1970 * 1000)
        // The floors of one walk are kept within the same millisecond, and the lowest is to come first.
        let taken = Set(files().compactMap { Int($0.lastPathComponent.prefix { $0.isNumber }) })
        while taken.contains(time) { time += 1 }
        let file = "\(time)\(isPartial ? Self.partial : "")-\(UUID())"
        let place = folder.appending(path: "\(file).\(Step.kept)")
        do {
            try RitbyAPI.body(scan: scan, roomPlan: roomPlan, name: name, label: label).write(to: place, options: .atomic)
        } catch where roomPlan != nil {
            // A full phone may still have room for the scan itself, which is a hundredth of the rest.
            try RitbyAPI.body(scan: scan, roomPlan: nil, name: name, label: label).write(to: place, options: .atomic)
        }
        give(file, to: office)
        return file
    }

    /// Another office may sign in on this phone before the scan has been sent. It is written once, beside the scan: the web is told of
    /// the office by the login, and the request stays as it is.
    private func give(_ file: String, to office: String?) {
        if let office, owner(of: file) == nil { try? Data(office.utf8).write(to: ownerMark(of: file), options: .atomic) }
    }
    private func owner(of file: String) -> String? { try? String(contentsOf: ownerMark(of: file), encoding: .utf8) }
    private func ownerMark(of file: String) -> URL { folder.appending(path: "\(file).office") }

    /// Another address. Also for one that is being sent just now: it is given its name when it has arrived.
    func name(_ file: String, _ name: String?) throws { try rewrite(file) { try RitbyAPI.body($0, named: name) } }

    /// What has been said about the scan since it was kept. Not when it has been saved, for then it may be on its way.
    func change(_ file: String, scan: Data) throws { if isOpen(file) { try rewrite(file) { try RitbyAPI.body($0, scan: scan) } } }

    /// Another floor was scanned, or this one was given another name.
    func label(_ file: String, _ label: House.Label) throws { if isOpen(file) { try rewrite(file) { try RitbyAPI.body($0, label: label) } } }

    private func isOpen(_ file: String) -> Bool { place(of: file).map { step(of: $0) == .kept } ?? false }

    private func rewrite(_ file: String, _ change: (Data) throws -> Data) throws {
        guard let place = place(of: file) else { return }
        let old = try Data(contentsOf: place)
        var new = try change(old)
        // What has been said about it may have made it too large to be sent.
        if new.count > RitbyAPI.largest { new = RitbyAPI.body(withoutRoomPlan: new) }
        guard new != old else { return }
        do {
            try new.write(to: place, options: .atomic)
        } catch {
            // No room for it all once more on a full phone.
            try RitbyAPI.body(withoutRoomPlan: new).write(to: place, options: .atomic)
        }
    }

    /// Without RoomPlan's own data. False when it was not there, or could not be taken away.
    private func isLighter(_ file: String) -> Bool {
        guard let place = place(of: file), let old = try? Data(contentsOf: place) else { return false }
        let new = RitbyAPI.body(withoutRoomPlan: old)
        return new != old && (try? new.write(to: place, options: .atomic)) != nil
    }

    /// When the person presses "Spara", or says that one that may have arrived has not.
    func release(_ file: String, office: String? = nil) throws {
        guard file != underWay, let place = place(of: file) else { return }
        give(file, to: office)
        try move(place, to: .json)
        refused[file] = nil
        try? FileManager.default.removeItem(at: mark(of: file))
        unsure.remove(file)
    }

    /// The oldest first.
    private func files() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { step(of: $0) != nil && id(of: $0) != nil && !arrived.contains(called($0)) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The newest first, as they are shown in the list.
    func waitingScans() -> [Waiting] {
        files().reversed().compactMap { file in
            guard let request = request(in: file) else { return nil }
            return Waiting(
                file: called(file), name: request.name, sheet: request.scan, isPartial: called(file).contains(Self.partial),
                isSaved: step(of: file) != .kept, asks: unsure.contains(called(file)), refusal: refused[called(file)], label: request.label,
                office: owner(of: called(file))
            )
        }
    }

    private nonisolated struct Request: Decodable {
        var scan: SheetPlan, name: String?, floor: String?, house: House.Label.Place?, isOwnFloor: Bool?
        var label: House.Label? { house.map { House.Label(floor: floor, house: $0, isOwnFloor: isOwnFloor) } }
    }
    private func request(in file: URL) -> Request? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Request.self, from: $0) }
    }

    /// Sends what waits, one at a time. Without a network it stops at the first, for the next would have to wait as well. `office` is
    /// the one that is signed in, and `others` are the scans that are not for it.
    func sendAll(with api: RitbyAPI, for office: String?, except others: Set<String>) async -> Outcome {
        var late: Outcome?
        var passed: Set<String> = []
        func isNext(_ file: URL) -> Bool {
            step(of: file) != .kept && refused[called(file)] == nil && !unsure.contains(called(file)) && !passed.contains(called(file))
                && !others.contains(called(file))
        }
        while let file = files().first(where: isNext), let id = id(of: file) {
            underWay = called(file)
            defer { underWay = nil }
            // Made before anybody had signed in: from here on it is this office's, also if the answer is lost.
            give(called(file), to: office)
            let name = request(in: file)?.name
            do {
                let plan: Int
                var isBefore = step(of: file) == .asked
                if isBefore {
                    // Asked once already, and the answer never came. So it is looked for before it is sent again.
                    switch try await look(for: file, with: api) {
                    case .there(let found): plan = found
                    case .notThere:
                        try? release(asked: file)
                        continue
                    case .tooEarly:
                        passed.insert(called(file))
                        late = late ?? .later(nil, after: 20)
                        continue
                    case .cannotTell:
                        unsure.insert(called(file))
                        continue
                    }
                } else if try await isBeforeThisApp(api) {
                    isBefore = true
                    plan = try await sendAsBefore(file, with: api)
                } else {
                    let scan = try await api.send(file, as: id)
                    plan = scan.id
                    if let place = place(of: called(file)) {
                        // It was given another address while it was on its way.
                        if let now = request(in: place), now.name != name { try? await api.rename(scan, to: now.name) }
                    } else {
                        // Thrown away while it was on its way.
                        try? await api.delete(scan)
                    }
                }
                // Today's web takes the address for itself, when the plan is there.
                if isBefore, let place = place(of: called(file)), let name = request(in: place)?.name { try? await api.setAddress(name, of: [plan]) }
                // Only now, with the plan's answer in hand.
                if place(of: called(file)) != nil { plans[called(file)] = plan }
                discard(called(file))
                arrived.insert(called(file))
            } catch {
                // If it has been thrown away in the meantime, it no longer matters how it went.
                guard place(of: called(file)) != nil else { continue }
                guard let failure = error as? APIFailure else { return .later(Self.noNetwork, after: 0) }
                if failure.needsLogin { return .needsLogin(failure.message) }
                // A login of the phone's own, and a web that no longer knows of any. The old way needs another one.
                if failure.isOlderWeb, api.token != nil { return .needsLogin("Logga in igen, så kommer allt på plats.") }
                // Too large with everything RoomPlan gave. The scan itself is a hundredth of that, and goes without it.
                if failure.status == 413, isLighter(called(file)) { continue }
                if failure.isFinal {
                    refused[called(file)] = failure.message
                } else if failure.status >= 500, failure.retryAfter == nil {
                    // It may be this scan that the server cannot manage. It must not stand in the way of the others.
                    passed.insert(called(file))
                    late = .later(failure.isUnreadable ? Self.noNetwork : failure.message, after: 0)
                } else {
                    return .later(failure.isUnreadable ? Self.noNetwork : failure.message, after: failure.retryAfter ?? 0)
                }
            }
        }
        return late ?? .empty
    }

    /// The web before /api/app/v1. Asked with a small question, and not with the whole scan.
    private func isBeforeThisApp(_ api: RitbyAPI) async throws -> Bool {
        // Only a web that knows this app gives a login of the phone's own.
        guard api.token == nil else { return false }
        do {
            _ = try await api.me()
            return false
        } catch let failure as APIFailure where failure.isOlderWeb {
            return true
        }
    }

    /// The same scan twice is two plans there. So the file says that the web has been asked, from before it is asked
    /// until there is a clear answer, also if the app is closed in between. Beside it lies which scan was the newest then.
    private func sendAsBefore(_ file: URL, with api: RitbyAPI) async throws -> Int {
        if let newest = try await api.newestScanAsBefore() {
            // Without this mark it goes all the same, and a person is asked if the answer is lost.
            try? JSONEncoder().encode(Asked(newest: newest, at: .now)).write(to: mark(of: called(file)), options: .atomic)
        }
        // Thrown away while the web was asked.
        guard place(of: called(file)) != nil else { throw CancellationError() }
        let asked = try move(file, to: .asked)
        do {
            return try await api.sendAsBefore(asked)
        } catch {
            if Self.isSurelyNotThere(after: error), place(of: called(file)) != nil { try release(asked: asked) }
            throw error
        }
    }

    private enum Found { case there(Int), notThere, tooEarly, cannotTell }

    /// Whether a scan that today's web was asked to take is there: one that has come since, with this scan's doors, windows
    /// and rooms, to the millimetre.
    private func look(for file: URL, with api: RitbyAPI) async throws -> Found {
        // Only the cookie opens the old routes.
        guard api.token == nil, let data = try? Data(contentsOf: mark(of: called(file))),
              let asked = try? JSONDecoder().decode(Asked.self, from: data), let scan = request(in: file)?.scan.scan
        else { return .cannotTell }
        guard let (plan, isSure) = try await api.scanAsBefore(like: scan, after: asked.newest) else { return .cannotTell }
        if let plan { return .there(plan) }
        if Date.now.timeIntervalSince(asked.at) < patience { return .tooEarly }
        return isSure ? .notThere : .cannotTell
    }

    private func release(asked file: URL) throws {
        try move(file, to: .json)
        try? FileManager.default.removeItem(at: mark(of: called(file)))
    }

    private static func isSurelyNotThere(after error: any Error) -> Bool {
        switch error {
        // Today's web takes everything back before it says in its own words that something went wrong.
        case let failure as APIFailure: (400..<500).contains(failure.status) || (failure.status >= 500 && !failure.isUnreadable)
        case let lost as URLError: [.cannotFindHost, .cannotConnectToHost, .dnsLookupFailed].contains(lost.code)
        default: false
        }
    }

    /// Throws away a scan, when the person says so.
    func discard(_ file: String) {
        if let place = place(of: file) { try? FileManager.default.removeItem(at: place) }
        for mark in [mark(of: file), ownerMark(of: file)] { try? FileManager.default.removeItem(at: mark) }
        refused[file] = nil
        unsure.remove(file)
    }

    private static let partial = "-partial"
    /// Said under the plan while it waits.
    static let noNetwork = "Väntar på nät"

    @discardableResult
    private func move(_ file: URL, to step: Step) throws -> URL {
        let new = folder.appending(path: "\(called(file)).\(step)")
        if new.lastPathComponent != file.lastPathComponent { try FileManager.default.moveItem(at: file, to: new) }
        return new
    }

    private func mark(of file: String) -> URL { folder.appending(path: "\(file).before") }
    private func place(of file: String) -> URL? { files().first { called($0) == file } }
    private func called(_ file: URL) -> String { file.deletingPathExtension().lastPathComponent }
    private func step(of file: URL) -> Step? { Step(rawValue: file.pathExtension) }
    private func id(of file: URL) -> UUID? { UUID(uuidString: String(called(file).suffix(36))) }
}
