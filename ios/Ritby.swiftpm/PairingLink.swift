import Foundation

/// What the QR code under Skannare says: which web app it belongs to, and the secret to hand back.
/// Nil for every other code, also one that leads to somebody else: it decides where people's homes are sent.
nonisolated struct PairingLink {
    /// The web app's own addresses. A new one goes in here before the web moves to it.
    static let hosts: Set = ["planritning.vercel.app"]

    let server: URL
    let secret: String

    init?(_ text: String) {
        guard var parts = URLComponents(string: text), parts.path == "/skannare/koppla", Self.isOurs(parts),
              let secret = parts.fragment, secret.count == 22
        else { return nil }
        parts.fragment = nil
        parts.query = nil
        parts.path = ""
        guard let server = parts.url else { return nil }
        self.server = server
        self.secret = secret
    }

    private static func isOurs(_ parts: URLComponents) -> Bool {
        #if DEBUG
        // A server on your own network.
        if parts.scheme == "http" { return true }
        #endif
        return parts.scheme == "https" && hosts.contains(parts.host ?? "") && parts.port == nil && parts.user == nil
    }
}
