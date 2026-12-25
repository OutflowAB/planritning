import Foundation

// The app's side of /api/app/v1, see docs/app-synk.md. Foundation only, so it can be checked on a Mac
// like WebAppClient, and `nonisolated` for the same reason.

/// An answer that was a no: the server's own code and words, or ours when it was not the server that answered.
nonisolated struct APIFailure: Error, LocalizedError, Equatable {
    var status: Int
    var code: String
    var message: String
    var retryAfter: Double?

    var errorDescription: String? { message }
    /// The login no longer counts: connect again. What waits to be sent stays where it is.
    var needsLogin: Bool { status == 401 }
    /// The same scan will be refused however many times it is sent.
    var isFinal: Bool { code == "invalid_scan" || code == "invalid_request" || status == 413 }
    /// The web is older than this app: the address is not one of its own.
    var isOlderWeb: Bool { status == 404 && code == "unreadable" }
}

extension Error {
    /// What went wrong, for the person. iOS words its own network errors in the phone's language and for programmers.
    nonisolated var words: String {
        let isNoContact = if case .network = self as? WebAppError { true } else { self is URLError }
        if isNoContact { return "Ingen kontakt med webben. Kontrollera nätet och försök igen." }
        return localizedDescription
    }
}

nonisolated struct Scan: Decodable, Identifiable, Hashable {
    var id: Int
    var clientId: UUID?
    var name: String?
    var title: String
    var sentAt: Date
    var isChanged: Bool
    var isSaved: Bool
    var isMine: Bool
    var canDelete: Bool
    var thumb: String
    var sheet: String
}

nonisolated struct ScanPage: Decodable {
    var scans: [Scan]
    var total: Int
    var next: String?
    /// Give it back next time, to hear only whether something has changed.
    var tag: String?
}

nonisolated struct Me: Decodable {
    var office: Office
    var limits: Limits

    nonisolated struct Office: Decodable {
        var name: String
        var accent: String
        var logo: Logo
    }
    nonisolated struct Logo: Decodable {
        var onLight: String
        var onDark: String
    }
    nonisolated struct Limits: Decodable {
        var scanBytes: Int
    }
}

/// What the phone tells about itself. The office sees it under Skannare.
nonisolated struct AboutPhone: Encodable {
    var name: String
    var model: String
    var systemVersion: String
    var appVersion: String
    var waiting = 0
}

nonisolated enum PairingCode {
    case digits(String)
    case secret(String)
}

nonisolated struct Connection: Decodable {
    nonisolated struct Office: Decodable { var name: String }
    var token: String
    var office: Office
}

nonisolated struct RitbyAPI {
    var server: URL
    /// The phone's own login. Without it a call carries the cookie from `WebAppClient.login`, as today.
    var token: String?

    func me() async throws -> Me {
        try decode(await call("GET", "/api/app/v1/me"))
    }

    /// A login of the phone's own: for whoever has just signed in with `WebAppClient.login`, or for a code from Skannare.
    func connect(with code: PairingCode? = nil, installation: UUID, about: AboutPhone) async throws -> Connection {
        nonisolated struct Question: Encodable {
            var code: String?
            var secret: String?
            var installationId: UUID
            var about: AboutPhone
            func encode(to encoder: any Encoder) throws {
                try about.encode(to: encoder)
                var fields = encoder.container(keyedBy: Key.self)
                try fields.encodeIfPresent(code, forKey: .code)
                try fields.encodeIfPresent(secret, forKey: .secret)
                try fields.encode(installationId, forKey: .installationId)
            }
            enum Key: CodingKey { case code, secret, installationId }
        }
        var question = Question(installationId: installation, about: about)
        switch code {
        case .digits(let digits): question.code = digits
        case .secret(let secret): question.secret = secret
        case nil: break
        }
        let path = code == nil ? "/api/app/v1/devices" : "/api/app/v1/devices/pair"
        return try decode(await call("POST", path, body: JSONEncoder().encode(question)))
    }

    /// Tells the office that the phone is there. Gives a new login when the old one is getting old.
    func checkIn(_ about: AboutPhone) async throws -> String? {
        nonisolated struct Answer: Decodable { var token: String? }
        let answer: Answer = try decode(await call("PUT", "/api/app/v1/devices/this", body: JSONEncoder().encode(about)))
        return answer.token
    }

    /// The phone no longer belongs to the office.
    func disconnect() async throws {
        _ = try await call("DELETE", "/api/app/v1/devices/this")
    }

    /// Sends a request that `body` made. As many times as it takes: the same id is the same plan.
    func send(_ file: URL, as id: UUID) async throws -> Scan {
        nonisolated struct Answer: Decodable { var scan: Scan }
        let answer: Answer = try decode(await call("PUT", "/api/app/v1/scans/\(id)", file: file))
        return answer.scan
    }

    /// To a web that has no /api/app/v1 yet. The request is the same, and it goes the way version 1.0 sends, with the
    /// cookie from `WebAppClient.login`. That way has no id for the scan, so an answer that is lost gives two plans.
    func sendAsBefore(_ file: URL) async throws {
        nonisolated struct Answer: Decodable {
            nonisolated struct Image: Decodable { var id: Int }
            var image: Image
        }
        do {
            let _: Answer = try decode(await call("POST", "/api/blank-floorplan", file: file))
        } catch var failure as APIFailure where failure.status == 400 {
            failure.code = "invalid_scan"
            throw failure
        }
    }

    /// The scans, the newest first. Nil when nothing has changed since the page that `tag` came with.
    func scans(after next: String? = nil, since tag: String? = nil) async throws -> ScanPage? {
        let cursor = next.map { "&cursor=\($0)" } ?? ""
        let (data, response) = try await call("GET", "/api/app/v1/scans?limit=50\(cursor)", since: tag)
        if response.statusCode == 304 { return nil }
        var page: ScanPage = try decode((data, response))
        page.tag = response.value(forHTTPHeaderField: "ETag")
        return page
    }

    func rename(_ scan: Scan, to name: String?) async throws {
        nonisolated struct Question: Encodable {
            var name: String?
            // Null has to be written out: it takes the name away.
            func encode(to encoder: any Encoder) throws {
                var fields = encoder.container(keyedBy: Key.self)
                try fields.encode(name, forKey: .name)
            }
            enum Key: CodingKey { case name }
        }
        _ = try await call("PATCH", "/api/app/v1/scans/\(scan.id)", body: JSONEncoder().encode(Question(name: name)))
    }

    func delete(_ scan: Scan) async throws {
        _ = try await call("DELETE", "/api/app/v1/scans/\(scan.id)")
    }

    /// `thumb` or `sheet` of a scan, or a logo. They need the login, which `AsyncImage` cannot send.
    func picture(_ address: String) async throws -> Data {
        try await call("GET", address).0
    }

    /// The request for one scan. The files are JSON already, so they are wrapped as they are.
    static func body(scan: Data, roomPlan: Data?, name: String?, limit: Int = 4_000_000) throws -> Data {
        var body = Data(#"{"scan":"#.utf8) + scan
        if let name { body += Data(#","name":"#.utf8) + (try JSONEncoder().encode(name)) }
        // Only for looking into a scan that came out wrong, so it stays at home when there is no room for it.
        if let roomPlan, body.count + roomPlan.count + 20 <= limit { body += Data(#","roomPlan":"#.utf8) + roomPlan }
        return body + Data("}".utf8)
    }

    private func call(
        _ method: String, _ path: String, body: Data? = nil, file: URL? = nil, since tag: String? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        // Resolved and not appended: the addresses in the answers have a query of their own.
        var request = URLRequest(url: URL(string: path, relativeTo: server)!)
        request.httpMethod = method
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if body != nil || file != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let tag { request.setValue(tag, forHTTPHeaderField: "If-None-Match") }
        // Pictures may be kept, their addresses change with the plan. Everything else is asked for anew.
        if !path.contains("/sheet?") { request.cachePolicy = .reloadIgnoringLocalCacheData }

        let answer: (data: Data, response: URLResponse)
        if let file {
            answer = try await URLSession.shared.upload(for: request, fromFile: file)
        } else {
            request.httpBody = body
            answer = try await URLSession.shared.data(for: request)
        }
        let response = answer.response as! HTTPURLResponse
        guard (200..<300).contains(response.statusCode) || response.statusCode == 304 else {
            nonisolated struct Refusal: Decodable { var code: String?, message: String }
            let refusal = try? JSONDecoder().decode(Refusal.self, from: answer.data)
            throw APIFailure(
                status: response.statusCode,
                code: refusal?.code ?? "unreadable",
                message: refusal?.message ?? "Oväntat svar från webben (\(response.statusCode)).",
                retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
            )
        }
        return (answer.data, response)
    }

    /// A Wi-Fi that wants you to sign in answers 200 with a page of its own, so a yes counts only when it can be read.
    private func decode<Answer: Decodable>(_ answer: (Data, HTTPURLResponse)) throws -> Answer {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(Answer.self, from: answer.0)
        } catch {
            throw APIFailure(status: answer.1.statusCode, code: "unreadable", message: "Oväntat svar från webben.")
        }
    }
}
