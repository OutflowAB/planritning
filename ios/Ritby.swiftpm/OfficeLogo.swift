import SwiftUI
import UIKit

/// The office's own logo, as the web gives it: finished to be shown, one for light things and one for dark. It may have any shape, so it
/// is always fitted into a box, and it is never coloured here. It is kept on the phone, so that it is there at once and without a network.
@Observable
final class OfficeLogo {
    struct Faces: Equatable {
        /// For a white sheet.
        var onLight: UIImage
        /// For the dark table.
        var onDark: UIImage
    }

    /// Nil before it has come the first time, and on a web that has none to give. Then the office's name stands in its place.
    private(set) var faces: Faces?

    @ObservationIgnored private let sync: Sync
    @ObservationIgnored private let folder: URL
    private enum Side: String, CaseIterable { case light, dark }

    init(sync: Sync, folder: URL = .applicationSupportDirectory.appending(path: "Logga")) {
        (self.sync, self.folder) = (sync, folder)
        if sync.login == nil { forget() } else { read() }
    }

    /// Asks whether the office has got another one. That is nearly always a very small answer.
    func refresh() async {
        guard let login = sync.login else { return forget() }
        let api = RitbyAPI(server: login.server, token: login.token)
        var fetched: [Side: (picture: Data, tag: String?)] = [:]
        for side in Side.allCases {
            let known = faces == nil ? nil : try? String(contentsOf: place(side, "tag"), encoding: .utf8)
            guard let (data, answer) = try? await api.call("GET", "/api/app/v1/logo?on=\(side.rawValue)", since: known) else { return }
            if answer.statusCode == 304 { continue }
            guard UIImage(data: data) != nil else { return }
            fetched[side] = (data, answer.value(forHTTPHeaderField: "ETag"))
        }
        guard !fetched.isEmpty, sync.login?.server == login.server else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (side, one) in fetched {
            try? one.picture.write(to: place(side, "png"), options: .atomic)
            try? Data((one.tag ?? "").utf8).write(to: place(side, "tag"), options: .atomic)
        }
        read()
    }

    /// It goes away with the login.
    func forget() {
        if faces != nil { faces = nil }
        try? FileManager.default.removeItem(at: folder)
    }

    private func read() {
        guard let onLight = UIImage(contentsOfFile: place(.light, "png").path(percentEncoded: false)), let onDark = UIImage(contentsOfFile: place(.dark, "png").path(percentEncoded: false)) else { return }
        faces = Faces(onLight: onLight, onDark: onDark)
    }

    private func place(_ side: Side, _ kind: String) -> URL { folder.appending(path: "\(side.rawValue).\(kind)") }
}

private struct OfficeLogoKey: EnvironmentKey { static let defaultValue: OfficeLogo.Faces? = nil }

extension EnvironmentValues {
    /// Set once, round the whole app. Every sheet that this phone draws has it in its corner.
    var officeLogo: OfficeLogo.Faces? {
        get { self[OfficeLogoKey.self] }
        set { self[OfficeLogoKey.self] = newValue }
    }
}

/// The logo in the box it may have, whatever shape it is.
struct LogoInBox: View {
    let picture: UIImage
    let wide: Double, high: Double
    var alignment = Alignment.leading

    var body: some View {
        Image(uiImage: picture)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(maxWidth: wide, maxHeight: high, alignment: alignment)
    }
}
