import Foundation

// Checks how the app sends and keeps in step, against a pretend web in this process: no network, no phone, no Xcode.
//   swiftc -swift-version 6 -default-isolation MainActor ios/Ritby.swiftpm/{ScanPlan,WebAppClient,RitbyAPI,Outbox,Sync,Keychain,PairingLink,HomeModel}.swift \
//     ios/SyncCheck/main.swift -o /tmp/sync-check && /tmp/sync-check

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}

/// Answers instead of the web, and remembers what it was asked.
nonisolated final class Web: URLProtocol, @unchecked Sendable {
    nonisolated struct Call { var method: String, path: String, body: Data, token: String? }
    nonisolated struct Answer {
        var status = 200
        var json = "{}"
        var headers: [String: String] = [:]
        static func no(_ status: Int, _ code: String, _ headers: [String: String] = [:]) -> Answer {
            Answer(status: status, json: #"{"code":"\#(code)","message":"\#(code)"}"#, headers: headers)
        }
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stored: [Call] = []
    /// Nil is no network.
    nonisolated(unsafe) static var answer: @Sendable (Call) -> Answer? = { _ in nil }
    static var calls: [Call] { lock.withLock { stored } }
    static func forgetCalls() { lock.withLock { stored = [] } }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host?.hasSuffix("ritby.test") == true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var piece = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&piece, maxLength: piece.count), count > 0 { body.append(contentsOf: piece[..<count]) }
            stream.close()
        }
        let path = request.url!.path + (request.url!.query.map { "?\($0)" } ?? "")
        let call = Call(method: request.httpMethod ?? "", path: path, body: body, token: request.value(forHTTPHeaderField: "Authorization"))
        Self.lock.withLock { Self.stored.append(call) }
        guard let answer = Self.answer(call) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

URLProtocol.registerClass(Web.self)

nonisolated func scanJSON(_ id: Int, _ name: String) -> String {
    #"{"id":\#(id),"name":"\#(name)","title":"\#(name)","sentAt":"2026-12-25T10:00:00Z","isChanged":false,"isSaved":false,"isMine":true,"canDelete":true,"thumb":"/t?v=1","sheet":"/s?v=1"}"#
}
let phone = #"{"id":"a","name":"iPhone","waiting":0}"#
let connected = #"{"token":"v1.ny","tokenExpiresAt":"2027-06-22T14:42:29Z","phone":\#(phone),"office":{"id":"konto-1","name":"Testkontoret"}}"#
let html = Web.Answer(status: 404, json: "<html>This page could not be found</html>")

/// The web as it is with everything in place.
let whole: @Sendable (Web.Call) -> Web.Answer? = { call in
    switch (call.method, call.path) {
    case ("POST", "/api/auth/login"): .init(json: #"{"success":true,"role":"user"}"#)
    case ("POST", "/api/app/v1/devices"), ("POST", "/api/app/v1/devices/pair"): .init(status: 201, json: connected)
    case ("PUT", "/api/app/v1/devices/this"): .init(json: #"{"phone":\#(phone),"token":null}"#)
    case ("GET", "/api/app/v1/me"): .init(json: ##"{"office":{"name":"Testkontoret","accent":"#000","logo":{"onLight":"","onDark":""}},"limits":{"scanBytes":4000000}}"##)
    case ("GET", _) where call.path.hasPrefix("/api/app/v1/scans?"): .init(json: #"{"scans":[\#(scanJSON(1, "Ekvägen 12"))],"total":1,"next":null}"#, headers: ["ETag": "\"1\""])
    case ("PUT", _) where call.path.hasPrefix("/api/app/v1/scans/"): .init(status: 201, json: #"{"scan":\#(scanJSON(1, "Ekvägen 12")),"created":true}"#)
    default: html
    }
}
/// The web as it is today, before the new one is out.
let older: @Sendable (Web.Call) -> Web.Answer? = { call in
    switch (call.method, call.path) {
    case ("POST", "/api/auth/login"): .init(json: #"{"success":true,"role":"user"}"#)
    case ("POST", "/api/blank-floorplan"): .init(json: #"{"image":{"id":7,"file_path":"generated/blank-7.png"}}"#)
    default: html
    }
}

let scan = try ScanPlan(
    walls: [.init(start: PlanPoint(x: 0, y: 0), end: PlanPoint(x: 5, y: 0), thickness: nil), .init(start: PlanPoint(x: 5, y: 0), end: PlanPoint(x: 5, y: 4), thickness: nil)],
    doors: [], windows: [], openings: [], rooms: [], objects: []
).jsonData()

struct Phone {
    let folder = URL.temporaryDirectory.appending(path: "sync-check-\(UUID())")
    let kept = UserDefaults(suiteName: "sync-check-\(UUID())")!
    let keychain = Keychain(service: "sync-check-\(UUID())")

    init(address: String = "https://\(UUID().uuidString.lowercased()).ritby.test") { kept.set(address, forKey: "webAppAddress") }

    /// The app as it is when it is opened.
    func open() -> Sync {
        Sync(outbox: Outbox(folder: folder), about: AboutPhone(name: "iPhone", model: "", systemVersion: "", appVersion: "1.1"), kept: kept, keychain: keychain)
    }
    var files: Int { (try? FileManager.default.contentsOfDirectory(atPath: folder.path).count) ?? 0 }
}

func until(_ what: String, line: Int = #line, _ done: () -> Bool) async {
    for _ in 0..<300 {
        if done() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    check(false, "waited in vain: \(what)", line: line)
}

// The same account as on the web is all it takes, and the address goes along with the scan.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: " anna@kontoret.se ", password: "x")
    check(sync.login?.token == "v1.ny", "the phone gets a login of its own")
    check(sync.office == "Testkontoret" && sync.email == "anna@kontoret.se", "it knows whose it is")
    let file = try await sync.add(scan: scan, roomPlan: Data("{}".utf8), name: "Ekvägen 12")
    await until("the scan is sent") { !sync.pending.contains(file) }
    let put = Web.calls.last { $0.method == "PUT" && $0.path.contains("/scans/") }!
    let body = try JSONSerialization.jsonObject(with: put.body) as! [String: Any]
    check(body["name"] as? String == "Ekvägen 12", "the address goes along")
    check(body["scan"] is [String: Any] && body["roomPlan"] is [String: Any], "and so does the scan as it was")
    check(put.token == "Bearer v1.ny", "with the phone's own login")
    check(phone.files == 0, "and nothing is left on the phone")
    await until("the list comes") { sync.scans?.count == 1 }
    check(phone.open().login == sync.login && phone.open().office == "Testkontoret", "opened again it is still signed in")
}

// No network: the scan is kept, also when the app is closed, and goes with the same id when the network is back.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    await sync.refresh()
    Web.answer = { _ in nil }
    Web.forgetCalls()
    let file = try await sync.add(scan: scan, roomPlan: nil, name: "Ekvägen 12")
    await until("it says why") { sync.message != nil }
    check(sync.pending == [file] && phone.files == 1, "the scan waits")
    check(sync.queue.first?.name == "Ekvägen 12" && sync.queue.first?.refusal == nil, "and is seen in the list")
    let tried = Web.calls.first { $0.method == "PUT" && $0.path.contains("/scans/") }!.path

    let opened = phone.open()
    Web.answer = whole
    Web.forgetCalls()
    opened.sendNow()
    await until("it goes when the app is opened") { phone.files == 0 && opened.inStep != nil }
    check(Web.calls.contains { $0.path == tried }, "with the id it had")
}

// The answer is lost on the way: it is sent again with the same id, so the office gets one plan.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    Web.forgetCalls()
    Web.answer = { call in call.path.contains("/scans/") ? .init(status: 200, json: "<html>Logga in på hotellets Wi-Fi</html>") : whole(call) }
    let file = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("an answer that is not ours does not count") { sync.message != nil }
    check(sync.pending.contains(file), "the scan is still there")
    Web.answer = whole
    sync.sendNow()
    await until("it goes") { !sync.pending.contains(file) }
    check(Set(Web.calls.filter { $0.path.contains("/scans/") }.map(\.path)).count == 1, "always with the same id")
}

// The office has disconnected the phone: it is asked to sign in again, and what waits is kept and then sent.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    await sync.refresh()
    Web.answer = { _ in .no(401, "device_disconnected") }
    let file = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("it is signed out") { sync.login == nil }
    check(sync.pending == [file] && sync.message == "device_disconnected" && sync.scans == nil, "the scan is kept, the office's list is not")
    Web.answer = whole
    try await sync.signIn(email: "a@b.se", password: "x")
    await until("it goes after signing in") { !sync.pending.contains(file) }
}

// The server will never take this one. The next is not held up by it.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    Web.answer = { call in call.path.contains("/scans/") ? .no(400, "invalid_scan") : whole(call) }
    let bad = try await sync.add(scan: scan, roomPlan: nil, name: "Fel")
    await until("it says why") { sync.refusal(of: bad) != nil }
    Web.answer = whole
    let good = try await sync.add(scan: scan, roomPlan: nil, name: "Rätt")
    await until("the next one goes") { !sync.pending.contains(good) && sync.queue.count == 1 }
    check(sync.refusal(of: bad) == "invalid_scan" && sync.waiting == 0, "the first is still there, and says why")
    await sync.discard(bad)
    check(sync.queue.isEmpty && phone.files == 0, "until it is thrown away")
}

// Today's web, before the new one is out: signs in and sends as version 1.0 does.
do {
    Web.answer = older
    Web.forgetCalls()
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    check(sync.login != nil && sync.login?.token == nil, "the login is a cookie")
    let file = try await sync.add(scan: scan, roomPlan: nil, name: "Ekvägen 12")
    await until("the scan is sent") { !sync.pending.contains(file) }
    check(Web.calls.filter { $0.path == "/api/blank-floorplan" }.count == 1, "once, the old way")
    await until("it knows that there is no list") { sync.hasNoList }
    Web.answer = { call in call.path == "/api/blank-floorplan" ? .init(status: 401, json: #"{"message":"Du är inte inloggad."}"#) : html }
    _ = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("a login that has run out is noticed") { sync.login == nil }
    check(sync.waiting == 1, "and the scan is kept")
}

// Whoever is signed in in version 1.0 still is after the update.
do {
    Web.answer = older
    let phone = Phone()
    phone.kept.set(true, forKey: "webAppSignedIn")
    phone.kept.set("a@b.se", forKey: "webAppEmail")
    let sync = phone.open()
    check(sync.login?.server == sync.server && sync.email == "a@b.se", "no signing in again")
    await sync.signOut()
    check(sync.login == nil && phone.open().login == nil, "and signed out is signed out")
}

// A wrong password gets the server's own words.
do {
    Web.answer = { _ in .init(status: 401, json: #"{"message":"Fel e-post eller lösenord."}"#) }
    let sync = Phone().open()
    do {
        try await sync.signIn(email: "a@b.se", password: "fel")
        check(false, "a wrong password must fail")
    } catch {
        check(error.localizedDescription == "Fel e-post eller lösenord.", "the server's own message, got \(error.localizedDescription)")
    }
    check(sync.login == nil, "nobody is signed in")
}

// The code from Skannare: only our own addresses.
check(PairingLink("https://planritning.vercel.app/skannare/koppla#6KfiXJV2H1g8xkUDnVP1bA")?.secret == "6KfiXJV2H1g8xkUDnVP1bA", "our own code")
check(PairingLink("https://planritning.vercel.app.fel.se/skannare/koppla#6KfiXJV2H1g8xkUDnVP1bA") == nil, "not somebody else's")

// What went wrong is said in the app's own words.
for lost in [URLError(.notConnectedToInternet) as any Error, WebAppError.network("Kunde inte nå webbappen.")] {
    check(lost.words == "Ingen kontakt med webben. Kontrollera nätet och försök igen.", "no contact, got \(lost.words)")
}
check(WebAppError.server("Fel lösenord.").words == "Fel lösenord.", "the web's own words are kept")

print("OK")
exit(0)
