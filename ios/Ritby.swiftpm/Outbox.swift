import Foundation

/// Scans that have not reached the office. Each is one file with the whole request in it, named by the scan's own id:
/// it is there after the app has been closed, and sent twice it is still one plan. What it ends with says how far
/// it has come, so that also is there after the app has been closed.
actor Outbox {
    enum Outcome { case empty, needsLogin(String), later(String, after: Double) }

    private enum Step: String {
        /// Finished. Nobody has pressed send yet.
        case kept
        /// On its way.
        case json
        /// Today's web has been asked to take it, and has not given an answer that can be trusted. It may be there.
        case asked
    }

    /// A scan that has not reached the office, to show in the list.
    nonisolated struct Waiting: Identifiable, Equatable {
        var file: String
        var name: String?
        var sheet: SheetPlan
        var scan: ScanPlan { sheet.scan }
        /// RoomPlan stopped before the whole home was scanned.
        var isPartial: Bool
        /// It goes nowhere until somebody presses send.
        var isKept: Bool
        /// The web has been asked to take it and never answered, so it may be there already.
        var mayHaveArrived: Bool
        /// Why it was not taken. Then it waits for the person and not for the network.
        var refusal: String?
        /// Which floor it is, and of which house. Nil for a home with one floor.
        var label: House.Label?
        var id: String { file }
    }

    private let folder: URL
    /// What the server refused, and why. It is tried again the next time the app starts.
    private var refused: [String: String] = [:]
    /// Arrived, should the file itself not let itself be taken away.
    private var arrived: Set<String> = []
    private var underWay: String?

    init(folder: URL = .applicationSupportDirectory.appending(path: "Skickas")) {
        self.folder = folder
    }

    /// As soon as the scan is finished. From here on it is safe. Returns what it is called, to follow it by.
    func keep(scan: Data, roomPlan: Data?, name: String?, label: House.Label? = nil, isPartial: Bool = false) throws -> String {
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
        return file
    }

    /// Another address, for a scan that is not on its way.
    func name(_ file: String, _ name: String?) throws { try rewrite(file) { try RitbyAPI.body($0, named: name) } }

    /// What has been said about the scan since it was kept.
    func change(_ file: String, scan: Data) throws { try rewrite(file) { try RitbyAPI.body($0, scan: scan) } }

    /// Another floor was scanned, or this one was given another name.
    func label(_ file: String, _ label: House.Label) throws { try rewrite(file) { try RitbyAPI.body($0, label: label) } }

    private func rewrite(_ file: String, _ change: (Data) throws -> Data) throws {
        guard let place = place(of: file), step(of: place) == .kept || refusal(of: place) != nil else { return }
        let old = try Data(contentsOf: place), new = try change(old)
        guard new != old else { return }
        do {
            try new.write(to: place, options: .atomic)
        } catch {
            // No room for it all once more on a full phone.
            try RitbyAPI.body(withoutRoomPlan: new).write(to: place, options: .atomic)
        }
    }

    /// When the person presses send, for the first time or once more.
    func release(_ file: String) throws {
        guard file != underWay, let place = place(of: file) else { return }
        try move(place, to: .json)
        refused[file] = nil
    }

    /// The oldest first.
    private func files() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { step(of: $0) != nil && id(of: $0) != nil && !arrived.contains(called($0)) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// The newest first, as they are shown in the list.
    func waitingScans() -> [Waiting] {
        nonisolated struct Request: Decodable {
            var scan: SheetPlan, name: String?, floor: String?, house: House.Label.Place?, isOwnFloor: Bool?
            var label: House.Label? { house.map { House.Label(floor: floor, house: $0, isOwnFloor: isOwnFloor) } }
        }
        return files().reversed().compactMap { file in
            guard let data = try? Data(contentsOf: file), let request = try? JSONDecoder().decode(Request.self, from: data) else { return nil }
            let refusal = refusal(of: file)
            return Waiting(
                file: called(file), name: request.name, sheet: request.scan, isPartial: called(file).contains(Self.partial),
                isKept: step(of: file) == .kept || (step(of: file) == .asked && refusal != nil),
                mayHaveArrived: step(of: file) == .asked, refusal: refusal, label: request.label
            )
        }
    }

    /// Sends what waits, one at a time. Without a network it stops at the first, for the next would have to wait as well.
    func sendAll(with api: RitbyAPI) async -> Outcome {
        var late: Outcome?
        var passed: Set<String> = []
        while let file = files().first(where: { step(of: $0) == .json && refused[called($0)] == nil && !passed.contains(called($0)) }),
            let id = id(of: file) {
            underWay = called(file)
            defer { underWay = nil }
            do {
                if try await isBeforeThisApp(api) {
                    try await sendAsBefore(file, with: api)
                } else {
                    let scan = try await api.send(file, as: id)
                    // Thrown away while it was on its way.
                    if place(of: called(file)) == nil { try? await api.delete(scan) }
                }
                // Only now, with the plan's answer in hand.
                discard(called(file))
                arrived.insert(called(file))
            } catch {
                // If it has been thrown away in the meantime, it no longer matters how it went. Nor is anything
                // asked of the web before the person has looked.
                guard let place = place(of: called(file)), step(of: place) == .json else { continue }
                guard let failure = error as? APIFailure else {
                    return .later("Ingen kontakt med webben. Skanningen skickas när nätet är tillbaka.", after: 0)
                }
                if failure.needsLogin { return .needsLogin(failure.message) }
                // A login of the phone's own, and a web that no longer knows of any. The old way needs another one.
                if failure.isOlderWeb, api.token != nil { return .needsLogin("Logga in igen för att skicka.") }
                if failure.isFinal {
                    refused[called(file)] = failure.message
                } else if failure.status >= 500, failure.retryAfter == nil {
                    // It may be this scan that the server cannot manage. It must not stand in the way of the others.
                    passed.insert(called(file))
                    late = .later(failure.message, after: 0)
                } else {
                    return .later(failure.message, after: failure.retryAfter ?? 0)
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
    /// until there is a clear answer, also if the app is closed in between.
    private func sendAsBefore(_ file: URL, with api: RitbyAPI) async throws {
        let asked = try move(file, to: .asked)
        do {
            try await api.sendAsBefore(asked)
        } catch {
            if Self.isSurelyNotThere(after: error), place(of: called(file)) != nil { try move(asked, to: .json) }
            throw error
        }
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
        refused[file] = nil
    }

    private static let partial = "-partial"

    /// Why it waits for the person.
    private func refusal(of file: URL) -> String? {
        if step(of: file) == .asked, called(file) != underWay {
            return "Inget svar kom. Se efter under Skannare på webben om skanningen är där, innan du skickar den igen."
        }
        return refused[called(file)]
    }

    @discardableResult
    private func move(_ file: URL, to step: Step) throws -> URL {
        let new = folder.appending(path: "\(called(file)).\(step)")
        if new.lastPathComponent != file.lastPathComponent { try FileManager.default.moveItem(at: file, to: new) }
        return new
    }

    private func place(of file: String) -> URL? { files().first { called($0) == file } }
    private func called(_ file: URL) -> String { file.deletingPathExtension().lastPathComponent }
    private func step(of file: URL) -> Step? { Step(rawValue: file.pathExtension) }
    private func id(of file: URL) -> UUID? { UUID(uuidString: String(called(file).suffix(36))) }
}
