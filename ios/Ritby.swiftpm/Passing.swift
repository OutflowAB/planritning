import Foundation

/// Files that are there for a moment: plans and scans to give away, and the pages of a file somebody has picked. iOS takes such files
/// away when it needs the room, which may be never, and they are drawings of people's homes. So they go when the app starts, and when
/// somebody signs out.
nonisolated enum Passing: String, CaseIterable {
    case shared = "Delas", scans = "Skanningar", papers = "Ritningar", fetched = "Hamtat"

    var folder: URL { .temporaryDirectory.appending(path: rawValue) }

    /// A folder of its own, for two files may have the same name.
    func place() throws -> URL {
        let place = folder.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        return place
    }

    func clear() { try? FileManager.default.removeItem(at: folder) }

    static func clearAll() {
        allCases.forEach { $0.clear() }
        // From before `RitbyAPI.session`: the system had kept the plans' pictures and their addresses.
        URLCache.shared.removeAllCachedResponses()
    }
}
