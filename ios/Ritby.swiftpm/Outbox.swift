import Foundation

/// Scans on their way to the office. Each is one file with the whole request in it, named by the scan's
/// own id: it is there after the app has been closed, and sent twice it is still one plan.
actor Outbox {
    enum Outcome { case empty, needsLogin(String), later(String, after: Double) }

    /// A scan that has not reached the office, to show in the list.
    nonisolated struct Waiting: Identifiable, Equatable {
        var file: String
        var name: String?
        var scan: ScanPlan
        /// When the server would not take it. Then it waits for the person and not for the network.
        var refusal: String?
        var id: String { file }
    }

    private let folder: URL
    /// What the server refused, and why. Tried again the next time the app starts.
    private(set) var refused: [URL: String] = [:]

    init(folder: URL = .applicationSupportDirectory.appending(path: "Skickas")) {
        self.folder = folder
    }

    /// Before anything is sent. From here on the scan is safe. Returns the file's name, to follow it by.
    func add(scan: Data, roomPlan: Data?, name: String?) throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The time comes first in the name, for the oldest to come first. The files' own dates would need
        // a reason in PrivacyInfo.xcprivacy.
        let file = folder.appending(path: "\(Int(Date.now.timeIntervalSince1970 * 1000))-\(UUID()).json")
        try RitbyAPI.body(scan: scan, roomPlan: roomPlan, name: name).write(to: file, options: .atomic)
        return file.lastPathComponent
    }

    /// The oldest first.
    func waiting() -> [URL] {
        files().filter { refused[$0] == nil }
    }

    private func files() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { id(of: $0) != nil }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// What waits, the newest first, as it is shown in the list.
    func waitingScans() -> [Waiting] {
        nonisolated struct Request: Decodable { var scan: ScanPlan, name: String? }
        return files().reversed().compactMap { file in
            guard let data = try? Data(contentsOf: file), let request = try? JSONDecoder().decode(Request.self, from: data) else { return nil }
            return Waiting(file: file.lastPathComponent, name: request.name, scan: request.scan, refusal: refused[file])
        }
    }

    /// Sends what waits, one at a time, and stops at the first that has to wait: the next would have to as well.
    func sendAll(with api: RitbyAPI) async -> Outcome {
        while let file = waiting().first, let id = id(of: file) {
            do {
                do {
                    _ = try await api.send(file, as: id)
                } catch let failure as APIFailure where failure.isOlderWeb {
                    try await api.sendAsBefore(file)
                }
                // Only now, with the plan's answer in hand.
                try FileManager.default.removeItem(at: file)
            } catch let failure as APIFailure where failure.needsLogin {
                return .needsLogin(failure.message)
            } catch let failure as APIFailure where failure.isFinal {
                refused[file] = failure.message
            } catch let failure as APIFailure {
                return .later(failure.message, after: failure.retryAfter ?? 0)
            } catch {
                return .later("Ingen kontakt med webben. Skanningen skickas när nätet är tillbaka.", after: 0)
            }
        }
        return .empty
    }

    /// Throws away a scan, when the person says so.
    func discard(_ name: String) {
        guard let file = files().first(where: { $0.lastPathComponent == name }) else { return }
        try? FileManager.default.removeItem(at: file)
        refused[file] = nil
    }

    private func id(of file: URL) -> UUID? {
        UUID(uuidString: String(file.deletingPathExtension().lastPathComponent.suffix(36)))
    }
}
