import Foundation

// Checks how the app sends and keeps in step, against a pretend web in this process: no network, no phone, no Xcode.
//   ios/checks.sh SyncCheck

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}

RitbyAPI.session = RitbyAPI.makeSession(answeredBy: [Web.self])

nonisolated func scanJSON(_ id: Int, _ name: String) -> String {
    #"{"id":\#(id),"name":"\#(name)","title":"\#(name)","sentAt":"2026-12-25T10:00:00Z","isChanged":false,"isSaved":false,"isMine":true,"canDelete":true,"thumb":"/t?v=1","sheet":"/s?v=1"}"#
}
let phone = #"{"id":"a","name":"iPhone","waiting":0}"#
/// Whose account it is that one signs in with.
nonisolated(unsafe) var konto = "konto-1"
let html = Web.Answer(status: 404, json: "<html>This page could not be found</html>")

/// The web as it is with everything in place.
let whole: @Sendable (Web.Call) -> Web.Answer? = { call in
    switch (call.method, call.path) {
    case ("POST", "/api/auth/login"): .init(json: #"{"success":true,"role":"user"}"#)
    case ("POST", "/api/app/v1/devices"), ("POST", "/api/app/v1/devices/pair"): .init(status: 201, json: #"{"token":"v1.ny","tokenExpiresAt":"2027-06-22T14:42:29Z","phone":\#(phone),"office":{"id":"\#(konto)","name":"Testkontoret"}}"#)
    case ("PUT", "/api/app/v1/devices/this"): .init(json: #"{"phone":\#(phone),"token":null}"#)
    case ("GET", "/api/app/v1/me"): .init(json: ##"{"office":{"id":"\##(konto)","name":"Testkontoret","accent":"#000","logo":{"onLight":"","onDark":""}},"limits":{"scanBytes":4000000}}"##)
    case ("GET", _) where call.path.hasPrefix("/api/app/v1/scans?"): .init(json: #"{"scans":[\#(scanJSON(1, "Ekvägen 12"))],"total":1,"next":null}"#, headers: ["ETag": "\"1\""])
    case ("DELETE", "/api/app/v1/scans/1"): .init()
    case ("PUT", _) where call.path.hasPrefix("/api/app/v1/scans/"): .init(status: 201, json: #"{"scan":\#(scanJSON(1, "Ekvägen 12")),"created":true}"#)
    default: html
    }
}
/// The scans that the web of today has, each with the widths of its doors in millimetres.
nonisolated(unsafe) var there: [(id: Int, doors: [Int])] = []
/// The web as it is today, before the new one is out.
let older: @Sendable (Web.Call) -> Web.Answer? = { call in
    switch (call.method, call.path) {
    case ("POST", "/api/auth/login"): return .init(json: #"{"success":true,"role":"user"}"#)
    case ("POST", "/api/blank-floorplan"): return .init(json: #"{"image":{"id":7,"file_path":"generated/blank-7.png"}}"#)
    case ("POST", "/api/image-label"): return .init(json: #"{"ids":[7],"label":""}"#)
    case ("GET", _) where call.path.hasPrefix("/api/images?kind=scans"):
        let rows = there.reversed().map { #"{"id":\#($0.id),"file_path":"generated/blank-\#($0.id).png","created_at":"2026-12-25T10:00:00Z"}"# }
        return .init(json: #"{"items":[\#(rows.joined(separator: ","))]}"#)
    case ("GET", _) where call.path.hasPrefix("/api/floorplan-document?imageId="):
        guard let one = there.first(where: { call.path.contains("imageId=\($0.id)&") }) else { return html }
        // 40 pixels to the metre on that sheet.
        let doors = one.doors.map { #"{"id":"a","type":"door","x":1,"y":1,"width":\#(Double($0) / 1000 * 40)}"# }
        return .init(json: #"{"document":{"version":1,"scale":{"pxPerMeter":40},"objects":[{"type":"wall","x2":3},\#(doors.joined(separator: ","))]},"sourceDocument":null,"updatedAt":""}"#)
    default: return html
    }
}

let scan = try ScanPlan(
    walls: [.init(start: PlanPoint(x: 0, y: 0), end: PlanPoint(x: 5, y: 0), thickness: nil), .init(start: PlanPoint(x: 5, y: 0), end: PlanPoint(x: 5, y: 4), thickness: nil)],
    doors: [.init(wall: 0, offset: 1, width: 0.812), .init(wall: 1, offset: 1, width: 0.905)], windows: [], openings: [], rooms: [], objects: []
).jsonData()

/// The phone's settings, without leaving a file for each run on the Mac.
nonisolated final class Settings: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
}

struct Phone {
    static var all: [Phone] = []
    let id = "sync-check-\(UUID())"
    let folder: URL
    let kept = Settings()
    let keychain: Keychain

    init(address: String = "https://\(UUID().uuidString.lowercased()).ritby.test") {
        folder = URL.temporaryDirectory.appending(path: id)
        keychain = Keychain(service: id)
        kept.set(address, forKey: "webAppAddress")
        Self.all.append(self)
    }

    /// Leaves nothing behind on the Mac it runs on.
    func clear() {
        for key in ["login", "installation"] { keychain.save(String?.none, key) }
        try? FileManager.default.removeItem(at: folder)
    }

    /// The app as it is when it is opened. The web of today gets a tenth of a second instead of its five minutes.
    func open(patience: Double = 0.1) -> Sync {
        Sync(outbox: Outbox(folder: folder, patience: patience), about: AboutPhone(name: "iPhone", model: "", systemVersion: "", appVersion: "1.1"), kept: kept, keychain: keychain, hasOwnServer: true)
    }
    var files: Int { (try? FileManager.default.contentsOfDirectory(atPath: folder.path).count) ?? 0 }
}

extension Sync {
    /// Finished, and saved at once.
    func add(scan: Data, roomPlan: Data?, name: String?) async throws -> String {
        let file = try await keep(scan: scan, roomPlan: roomPlan, name: name)
        try await save(file)
        return file
    }
    var pending: Set<String> { Set(queue.filter { $0.isSaved && $0.refusal == nil && !$0.asks }.map(\.file)) }
    func refusal(of file: String) -> String? { queue.first { $0.file == file }?.refusal }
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
    check(sync.pending == [file] && phone.files == 2, "the scan waits, and beside it stands whose it is")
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

// Too large with all that RoomPlan gave: it goes without that, and is refused only when the scan itself is too large. On today's web too.
for (web, way) in [(whole, "/scans/"), (older, "/api/blank-floorplan")] {
    Web.answer = web
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    @Sendable nonisolated func isLarge(_ call: Web.Call) -> Bool { call.path.contains(way) && call.method != "GET" }
    Web.answer = { call in isLarge(call) && String(decoding: call.body, as: UTF8.self).contains("roomPlan") ? .init(status: 413, json: "FUNCTION_PAYLOAD_TOO_LARGE") : web(call) }
    Web.forgetCalls()
    let file = try await sync.add(scan: scan, roomPlan: Data(#"{"rum":[1.1]}"#.utf8), name: "Ekvägen 12")
    await until("it goes without") { sync.queue.isEmpty }
    let sent = Web.calls.filter(isLarge).map { String(decoding: $0.body, as: UTF8.self) }
    check(sent.count == 2 && sent[1] == #"{"name":"Ekvägen 12","scan":"# + String(decoding: scan, as: UTF8.self) + "}" && !file.isEmpty, "once more, with the scan as it was")
    Web.answer = { call in isLarge(call) ? .init(status: 413, json: "FUNCTION_PAYLOAD_TOO_LARGE") : web(call) }
    Web.forgetCalls()
    let large = try await sync.add(scan: scan, roomPlan: Data(#"{"rum":[1.1]}"#.utf8), name: nil)
    await until("it says why") { sync.refusal(of: large) != nil }
    check(Web.calls.filter(isLarge).count == 2, "and no more than that")
}

// What is said about a scan may make the request too large to be sent. What RoomPlan gave is what has to go.
do {
    let phone = Phone(), sync = phone.open()
    let raw = Data(("\"" + String(repeating: "a", count: RitbyAPI.largest - scan.count - 1200) + "\"").utf8)
    let file = try await sync.keep(scan: scan, roomPlan: raw, name: "Ekvägen 12")
    let place = phone.folder.appending(path: "\(file).kept")
    check(try Data(contentsOf: place).count > raw.count, "it is there while there is room for it")
    var large = try JSONDecoder().decode(ScanPlan.self, from: scan)
    large.rooms = (0..<60).map { .init(name: "Rum \($0)", center: PlanPoint(x: Double($0), y: 0), outline: nil) }
    try await sync.change(file, scan: large.jsonData())
    let now = try Data(contentsOf: place)
    check(now.count < raw.count && sync.queue[0].scan.rooms.count == 60 && sync.queue[0].name == "Ekvägen 12", "and gives way to what has been said: \(now.count)")
}

// A finished scan is on the phone before anybody has pressed anything, and is not sent until somebody does.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    Web.forgetCalls()
    let file = try await sync.keep(scan: scan, roomPlan: Data(#"{"rum":[1.1]}"#.utf8), name: nil)
    try await sync.name(file, #"Ekvägen "scan":12"#)
    sync.sendNow()
    await until("it has looked") { sync.inStep != nil && Web.calls.contains { $0.path.hasSuffix("/devices/this") } }
    try await Task.sleep(for: .milliseconds(100))
    check(!Web.calls.contains { $0.method == "PUT" && $0.path.contains("/scans/") } && sync.waiting == 0, "nothing goes by itself")

    let opened = phone.open()
    opened.sendNow()
    await until("it is there when the app has been closed") { opened.unsaved.count == 1 }
    check(opened.queue.first?.name == #"Ekvägen "scan":12"#, "with its address")
    try await opened.name(file, "Ekvägen 14 B")
    try await opened.save(file)
    await until("then it goes") { phone.files == 0 && opened.queue.isEmpty }
    let put = Web.calls.filter { $0.method == "PUT" && $0.path.contains("/scans/") }
    check(put.count == 1, "once")
    let sent = String(decoding: put[0].body, as: UTF8.self)
    check(sent == #"{"name":"Ekvägen 14 B","scan":"# + String(decoding: scan, as: UTF8.self) + #","roomPlan":{"rum":[1.1]}}"#, "with the last address, and the scan untouched")
}

// Pressed while nobody is signed in: it is as safe as any other, and goes when somebody has signed in.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    let file = try await sync.add(scan: scan, roomPlan: nil, name: "Ekvägen 12")
    check(sync.pending == [file] && phone.files == 1, "it waits")
    try await sync.signIn(email: "a@b.se", password: "x")
    await until("it goes by itself") { sync.queue.isEmpty }
}

// Another office signs in on the phone. What waits for the first one stays here until that one is back, also when the app has been closed
// and when the web can give no login of the phone's own.
for hasLogins in [true, false] {
    konto = "konto-1"
    let web: @Sendable (Web.Call) -> Web.Answer? = { call in !hasLogins && call.path == "/api/app/v1/devices" ? .no(503, "pairing_unavailable") : whole(call) }
    Web.answer = web
    let phone = Phone()
    var sync = phone.open()
    let early = try await sync.add(scan: scan, roomPlan: nil, name: "Före")
    try await sync.signIn(email: "a@ett.se", password: "x")
    await until("what was made before anybody had signed in goes to the first") { sync.queue.isEmpty && !early.isEmpty }
    Web.answer = { call in call.method == "PUT" && call.path.contains("/scans/") ? nil : web(call) }
    let first = try await sync.add(scan: scan, roomPlan: nil, name: "Ett")
    await until("it waits") { sync.message != nil }
    check(sync.queue[0].office == "konto-1" && sync.waiting == 1, "it is known whose it is")
    await sync.signOut()
    check(sync.words(for: sync.queue[0]) == "Väntar på att du loggar in", "and nothing more is said about it when nobody is signed in")

    konto = "konto-2"
    Web.answer = web
    Web.forgetCalls()
    try await sync.signIn(email: "b@tva.se", password: "x")
    _ = try await sync.add(scan: scan, roomPlan: nil, name: "Två")
    await until("the other office's own goes") { sync.queue.map(\.file) == [first] && sync.inStep != nil }
    sync = phone.open()
    sync.sendNow()
    await sync.refresh()
    await until("the app has looked") { sync.inStep != nil && sync.queue.count == 1 }
    try await Task.sleep(for: .milliseconds(100))
    let sent = Web.calls.filter { $0.method == "PUT" && $0.path.contains("/scans/") }.map { String(decoding: $0.body, as: UTF8.self) }
    check(sent.count == 1 && sent[0].contains("Två"), "and nothing of the first one's: \(sent.count)")
    check(sync.waiting == 0 && sync.words(for: sync.queue[0]) == "Hör till ett annat kontor", "which is said")

    await sync.signOut()
    konto = "konto-1"
    try await sync.signIn(email: "a@ett.se", password: "x")
    await until("it goes when the first one is back") { sync.queue.isEmpty && phone.files == 0 }
    check(!String(decoding: Web.calls.last { $0.method == "PUT" && $0.path.contains("/scans/") }!.body, as: UTF8.self).contains("konto"), "and the request is as it was")
}

// The server falls over on one scan: the others go, and that one is tried again.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    let first = try await sync.add(scan: scan, roomPlan: nil, name: "Svår")
    let second = try await sync.add(scan: scan, roomPlan: nil, name: "Lätt")
    Web.answer = { call in String(decoding: call.body, as: UTF8.self).contains("Svår") ? .no(500, "server_error") : whole(call) }
    try await sync.signIn(email: "a@b.se", password: "x")
    await until("the other one goes") { sync.pending == [first] }
    check(!sync.queue.contains { $0.file == second } && sync.message == "server_error", "and the first says why")
    Web.answer = whole
    sync.sendNow()
    await until("it goes when the server can") { sync.queue.isEmpty }
}

// What was refused can be sent once more, and is on its way from the moment one presses.
do {
    Web.answer = { call in call.path.contains("/scans/") ? .no(400, "invalid_scan") : whole(call) }
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    let file = try await sync.add(scan: scan, roomPlan: nil, name: "Ekvägen 12")
    await until("it is refused") { sync.refusal(of: file) != nil }
    Web.answer = whole
    try await sync.save(file)
    check(sync.pending == [file] || sync.queue.isEmpty, "it is never said to be sent before it is")
    await until("it goes") { sync.queue.isEmpty }
}

// Thrown away while it is being sent: nothing is said to have gone wrong, and the next one goes.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    Web.answer = { call in
        if call.path.contains("/scans/") { Thread.sleep(forTimeInterval: 0.15) }
        return whole(call)
    }
    Web.forgetCalls()
    let first = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("it is on its way") { Web.calls.contains { $0.method == "PUT" && $0.path.contains("/scans/") } }
    await sync.discard(first)
    _ = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("both are gone") { sync.queue.isEmpty && phone.files == 0 }
    check(Web.calls.filter { $0.method == "DELETE" && $0.path == "/api/app/v1/scans/1" }.count == 1, "the first one from the office as well")
    check(sync.message == nil, "and all is well, got \(sync.message ?? "")")
}

// What was said about one scan is not said about the next, and not when nothing waits.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    Web.answer = { _ in nil }
    let first = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("it says why") { sync.message != nil }
    await sync.discard(first)
    sync.sendNow()
    await until("nothing waits, and nothing is said") { sync.message == nil }
    let second = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("it says why") { sync.message != nil }
    Web.answer = whole
    try await sync.save(second)
    check(sync.message == nil, "pressed again it is on its way, not without a network")
    await until("it goes") { sync.queue.isEmpty }
}

// The network comes back while a try without it is just failing: the next one is made at once.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    await until("it is at rest") { sync.inStep != nil }
    Web.forgetCalls()
    Web.answer = { call in
        if call.path.contains("/scans/") { Thread.sleep(forTimeInterval: 0.2) }
        return nil
    }
    _ = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("it tries") { Web.calls.contains { $0.path.contains("/scans/") } }
    Web.answer = whole
    sync.sendNow()
    await until("it goes, well within the five seconds it would have rested") { sync.queue.isEmpty }
}

// A full phone: the address one already sees needs no writing, so a kept scan can always be sent. What RoomPlan has of
// its own is left out before the scan is.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    let file = try await sync.keep(scan: scan, roomPlan: nil, name: "Ekvägen 12", isPartial: true)
    check(sync.queue.first?.isPartial == true && phone.open().queue.isEmpty, "what is missing from it is remembered")
    let before = try FileManager.default.attributesOfItem(atPath: phone.folder.appending(path: "\(file).kept").path)[.systemFileNumber] as? Int
    try await sync.name(file, "Ekvägen 12")
    let after = try FileManager.default.attributesOfItem(atPath: phone.folder.appending(path: "\(file).kept").path)[.systemFileNumber] as? Int
    check(before == after, "the same address is not written again")
    let whole = try RitbyAPI.body(scan: scan, roomPlan: Data(#"{"x":{"y":1}}"#.utf8), name: #"A ","roomPlan": B"#)
    check(try JSONSerialization.jsonObject(with: whole) is [String: Any], "a whole request")
    let short = try JSONSerialization.jsonObject(with: RitbyAPI.body(withoutRoomPlan: whole)) as? [String: Any]
    check(short?["roomPlan"] == nil && short?["scan"] is [String: Any] && short?["name"] as? String == #"A ","roomPlan": B"#, "and the scan alone, with its address")
    try await sync.save(file)
    await until("it goes") { sync.queue.isEmpty }
}

// The phone is asked for time while something is being sent, and gives it back.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    var held: [Bool] = []
    sync.onSending = { held.append($0) }
    try await sync.signIn(email: "a@b.se", password: "x")
    _ = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("it is sent") { sync.queue.isEmpty && held.last == false }
    check(held.contains(true), "time is asked for")
}

// Today's web has no list to give, but it has answered, and the account page says so.
do {
    Web.answer = older
    let sync = Phone().open()
    try await sync.signIn(email: "a@b.se", password: "x")
    await sync.refresh()
    check(sync.hasNoList && sync.inStep != nil, "in step")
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
    check(Web.address(given: 7) == "Ekvägen 12", "and the address after it")
    check(sync.arrived[7]?.file == file, "the phone knows which plan it has become")
    await until("it knows that there is no list") { sync.hasNoList }
    Web.answer = { call in call.path == "/api/blank-floorplan" ? .init(status: 401, json: #"{"message":"Du är inte inloggad."}"#) : html }
    _ = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("a login that has run out is noticed") { sync.login == nil }
    check(sync.waiting == 1, "and the scan is kept")
}

// The old way has no id for a scan. When the answer is lost it is looked for, and it is sent again only when it is not there:
// always one plan, and nobody is asked. Whatever came instead of an answer, and also when the app has been closed since.
for (what, instead) in [
    ("the answer is lost", Web.Answer(lost: .networkConnectionLost)), ("no answer in time", .init(lost: .timedOut)),
    ("the network says it was never there", .init(lost: .notConnectedToInternet)), ("the answer is cut short", .init(lost: .cannotParseResponse)),
    ("the function is ended", .init(status: 504, json: "FUNCTION_INVOCATION_TIMEOUT")), ("somebody else answers", .init(json: "<html>")),
] {
    for hasArrived in [true, false] {
        there = [(3, [812, 905]), (4, [700])]
        Web.answer = older
        let phone = Phone()
        let sync = phone.open()
        try await sync.signIn(email: "a@b.se", password: "x")
        Web.answer = { call in
            guard call.path == "/api/blank-floorplan" else { return older(call) }
            // A colleague sent one at the same time.
            there.append((5, [812, 760]))
            if hasArrived { there.append((6, [905, 812])) }
            return instead
        }
        Web.forgetCalls()
        let file = try await sync.add(scan: scan, roomPlan: nil, name: "Ekvägen 12")
        await until("the web is asked: \(what)") { Web.calls.contains { $0.path == "/api/blank-floorplan" } }
        Web.answer = older
        let opened = phone.open()
        await until("it is saved here all the while") { sync.queue.first?.isSaved == true }
        sync.use(nil)
        opened.sendNow()
        await until("it is found or sent: \(what), \(hasArrived)") {
            opened.sendNow()
            return opened.queue.isEmpty && opened.inStep != nil
        }
        check(Web.calls.filter { $0.path == "/api/blank-floorplan" }.count == (hasArrived ? 1 : 2), "one plan: \(what), \(hasArrived)")
        check(!Web.calls.contains { $0.method == "PUT" && $0.path.contains("/scans/") }, "and the whole scan only that way")
        check(Web.address(given: hasArrived ? 6 : 7) == "Ekvägen 12", "with its address")
        check(phone.files == 0 && opened.arrived.count <= 1 && !file.isEmpty, "and nothing is left behind")
    }
}

// Today's web may still be at work, so for five minutes a scan that is not there yet is only looked for.
do {
    there = []
    Web.answer = older
    let phone = Phone()
    let sync = phone.open(patience: 330)
    try await sync.signIn(email: "a@b.se", password: "x")
    Web.answer = { call in call.path == "/api/blank-floorplan" ? .init(isNever: true) : older(call) }
    Web.forgetCalls()
    let file = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("it is asked") { Web.calls.contains { $0.path == "/api/blank-floorplan" } }
    check(sync.pending == [file], "it is on its way for as long as it is")
    let opened = phone.open(patience: 330)
    Web.answer = older
    opened.sendNow()
    await until("it has looked") { Web.calls.count { $0.path.hasPrefix("/api/images?kind=scans") } >= 2 }
    try await Task.sleep(for: .milliseconds(150))
    check(Web.calls.filter { $0.path == "/api/blank-floorplan" }.count == 1 && opened.pending == [file], "and is not sent again yet")
    check(opened.words(for: opened.queue[0]) == "Sparas", "and nothing is said to be wrong")
    there = [(8, [812, 905])]
    opened.sendNow()
    await until("then it is there") { opened.queue.isEmpty }
    check(opened.arrived[8]?.file == file, "and is known again")
}

// Nothing to know it by, or a web that cannot show what it has: then, and only then, a person is asked.
for hasList in [true, false] {
    there = []
    Web.answer = { call in !hasList && call.path.hasPrefix("/api/images") ? .init(status: 400, json: #"{"message":"Ogiltig listtyp."}"#) : older(call) }
    let usual = Web.answer
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    Web.answer = { call in call.path == "/api/blank-floorplan" ? .init(lost: .networkConnectionLost) : usual(call) }
    Web.forgetCalls()
    let bare = try ScanPlan(walls: [.init(start: PlanPoint(x: 0, y: 0), end: PlanPoint(x: 5, y: 0), thickness: nil)], doors: [], windows: [], openings: [], rooms: [], objects: []).jsonData()
    let file = try await sync.add(scan: hasList ? bare : scan, roomPlan: nil, name: "Ekvägen 12")
    await until("it is asked") { Web.calls.contains { $0.path == "/api/blank-floorplan" } }
    Web.answer = usual
    await until("a person is asked") {
        sync.sendNow()
        return sync.queue.first?.asks == true
    }
    check(sync.waiting == 0 && sync.words(for: sync.queue[0]) == "Finns den redan på webben?", "in plain words")
    check(Web.calls.filter { $0.path == "/api/blank-floorplan" }.count == 1, "and it is not sent again by itself")
    try await sync.name(file, "Ekvägen 14")
    try await sync.save(file)
    await until("unless one says so") { sync.queue.isEmpty && phone.files == 0 }
    check(String(decoding: Web.calls.last { $0.path == "/api/blank-floorplan" }!.body, as: UTF8.self).contains("Ekvägen 14"), "with the address one gave it")
}

// Given another address while it is on its way: that is the one it has at the office.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    Web.answer = { call in
        if call.method == "PUT", call.path.contains("/scans/") { Thread.sleep(forTimeInterval: 0.2) }
        return call.method == "PATCH" ? .init() : whole(call)
    }
    Web.forgetCalls()
    let file = try await sync.add(scan: scan, roomPlan: nil, name: "Ekvägen 12")
    await until("it is on its way") { Web.calls.contains { $0.method == "PUT" && $0.path.contains("/scans/") } }
    try await sync.name(file, "Ekvägen 14")
    check(sync.queue.first?.name == "Ekvägen 14", "it is seen at once")
    await until("it goes") { sync.queue.isEmpty }
    check(Web.calls.contains { $0.method == "PATCH" && String(decoding: $0.body, as: UTF8.self) == #"{"name":"Ekvägen 14"}"# }, "and the office hears it")
}

// A clear no from today's web, or none at all, is no plan there. Then it is tried again without asking anybody.
for no in [Web.Answer(status: 500, json: #"{"message":"Kunde inte skapa planritningen."}"#), .init(lost: .cannotConnectToHost)] {
    Web.answer = older
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    Web.answer = { call in call.path == "/api/blank-floorplan" ? no : older(call) }
    let file = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("it says why") { sync.message != nil }
    check(sync.pending == [file], "it waits")
    Web.answer = older
    sync.sendNow()
    await until("and goes") { sync.queue.isEmpty }
}

// Thrown away while today's web is asked who it is: a file that is gone is never sent as an empty plan.
do {
    Web.answer = older
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    await sync.refresh()
    Web.answer = { call in
        if call.path == "/api/app/v1/me" { Thread.sleep(forTimeInterval: 0.2) }
        return older(call)
    }
    Web.forgetCalls()
    let file = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("it is asked") { Web.calls.contains { $0.path == "/api/app/v1/me" } }
    await sync.discard(file)
    try await Task.sleep(for: .milliseconds(400))
    check(!Web.calls.contains { $0.path == "/api/blank-floorplan" }, "nothing is sent")
}

// A web that is gone for a moment signs nobody out.
do {
    Web.answer = older
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    Web.answer = { _ in html }
    let file = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("it has tried") { sync.message != nil || sync.refusal(of: file) != nil || sync.login == nil }
    check(sync.login != nil && sync.queue.count == 1, "still signed in, and the scan is there")
}

// The new web has been taken back: the phone's own login means nothing to the one before. One signs in, and it goes.
do {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    Web.answer = older
    _ = try await sync.add(scan: scan, roomPlan: nil, name: nil)
    await until("it asks one to sign in") { sync.login == nil && sync.message != nil }
    try await sync.signIn(email: "a@b.se", password: "x")
    await until("and goes the old way") { sync.queue.isEmpty }
}

// Whoever is signed in in version 1.0 still is after the update.
do {
    Web.answer = older
    let phone = Phone()
    phone.kept.set(true, forKey: "webAppSignedIn")
    phone.kept.set("a@b.se", forKey: "webAppEmail")
    let sync = phone.open()
    check(sync.login?.server == sync.server && sync.email == "a@b.se", "no signing in again")
    // A scan to share by hand, and the pages of a file somebody picked.
    let files = try [Passing.scans, .papers].map { try $0.place().appending(path: "ritning") }
    for file in files { try Data("en bostad".utf8).write(to: file) }
    await sync.signOut()
    check(sync.login == nil && phone.open().login == nil, "and signed out is signed out")
    check(files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) }, "with nothing left of anybody's home")
    check(RitbyAPI.session.configuration.urlCache == nil, "nor anything that the system has kept of the web's answers")
}

// The app is taken away from the phone and put back: the keychain is still there, and the settings are not. Nobody is signed in.
for hasEmail in [true, false] {
    Web.answer = whole
    let phone = Phone()
    let sync = phone.open()
    if hasEmail { try await sync.signIn(email: "a@b.se", password: "x") } else { try await sync.connect(to: sync.server, with: .digits("123456")) }
    check(phone.open().login != nil, "closed and opened it is signed in")
    let id = phone.keychain.load(UUID.self, "installation")
    for key in ["webAppEmail", "officeName", "officeId", "hasScanned"] { phone.kept.removeObject(forKey: key) }
    check(phone.open().login == nil && phone.keychain.load(Login.self, "login") == nil, "put back it is not")
    check(id != nil && phone.keychain.load(UUID.self, "installation") == id, "and it is the same phone at the office")
}

// In version 1.0 everybody wrote the web's address. What was written wrong there cannot be seen in this one, so it does not count.
do {
    let phone = Phone(address: "https://planritning.versel.app")
    let sync = Sync(outbox: Outbox(folder: phone.folder), about: AboutPhone(name: "", model: "", systemVersion: "", appVersion: ""), kept: phone.kept, keychain: phone.keychain, hasOwnServer: false)
    check(sync.server == Sync.webApp, "one signs in to Ritby")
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

// The floors of a house lie as one home. One scanned floor by floor has its entrance floor as number 50 and no count of its floors, and a
// name that nobody has given goes by its place among those there are, as on the web.
do {
    func floor(_ id: Int, _ file: String, _ name: String? = nil) -> Plan {
        Plan(id: id, filePath: "generated/\(file).png", address: "Ekvägen 12", floor: name, createdAt: .now, isScan: true, isFinished: true, isBegun: false, canDelete: false, thumb: "", sheet: "")
    }
    let scanned = Home.all(of: [floor(9, "blank-b-g3f9a1c2e77b0-f51-n99"), floor(8, "blank-a-g3f9a1c2e77b0-f50-n99", "Entréplan"), floor(7, "blank-c")])
    check(scanned.map { $0.floors.map(\.id) } == [[8, 9], [7]], "one house with the lowest first, and one home by itself")
    check(scanned[0].floors.map(scanned[0].name) == ["Entréplan", "Våning 2"], "got \(scanned[0].floors.map(scanned[0].name))")
    let drawn = Home.all(of: [floor(6, "e-g0123456789ab-f2-n3"), floor(5, "d-g0123456789ab-f0-n3")])
    check(drawn[0].floors.map(drawn[0].name) == ["Våning 1", "Våning 3"], "where the floors are counted, one that is gone leaves its number")
    let alone = Home.all(of: [floor(4, "blank-d-g3f9a1c2e77b1-f50-n99")])[0]
    check(alone.name(of: alone.floors[0]) == nil, "a house with one floor is a plan like any other")
    // Halfway: the entrance floor is at the office, and the one above it waits for the network.
    let scan = Outbox.Waiting(
        file: "1766720000000-\(UUID())", name: "Ekvägen 12", sheet: SheetPlan(ScanPlan(walls: [], doors: [], windows: [], openings: [], rooms: [], objects: [])),
        isPartial: false, isSaved: true, asks: false, label: House.Label(floor: "Övervåning", house: .init(run: "3f9a1c2e77b0", level: 51))
    )
    let halfway = Home.all(of: [Plan(scan), floor(8, "blank-a-g3f9a1c2e77b0-f50-n99", "Entréplan")])
    check(halfway.count == 1 && halfway[0].floors.map(halfway[0].name) == ["Entréplan", "Övervåning"], "the two are one house, with their names")
    check(halfway[0].waiting?.file == scan.file && scanned[0].waiting == nil, "it is on its way until the last floor is there")
}

// What went wrong is said in the app's own words.
for lost in [URLError(.notConnectedToInternet) as any Error, WebAppError.network("Kunde inte nå webbappen.")] {
    check(lost.words == "Ingen kontakt med webben. Kontrollera nätet och försök igen.", "no contact, got \(lost.words)")
}
check(WebAppError.server("Fel lösenord.").words == "Fel lösenord.", "the web's own words are kept")

Phone.all.forEach { $0.clear() }
print("OK")
exit(0)
