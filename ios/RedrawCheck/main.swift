import Foundation

// Checks that an old drawing becomes one plan and never two, whatever happens to the line or to the app on the way: a plan costs credits.
// Against a pretend web in this process: ios/checks.sh RedrawCheck

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}

/// The phone's own settings are left alone.
nonisolated final class Settings: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func array(forKey key: String) -> [Any]? { values[key] as? [Any] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
}

/// The app on a phone of its own, and what is left of it when it is closed.
struct Phone {
    let folder = URL.temporaryDirectory.appending(path: "redraw-check-\(UUID())"), kept = Settings(), keychain = Keychain(service: "redraw-check-\(UUID())")

    func open() -> (sync: Sync, redraws: Redraws) {
        kept.set("https://ritas.ritby.test", forKey: "webAppAddress")
        let sync = Sync(
            outbox: Outbox(folder: folder.appending(path: "Skickas")), about: AboutPhone(name: "", model: "", systemVersion: "", appVersion: ""),
            kept: kept, keychain: keychain, hasOwnServer: true
        )
        let access = WebAccess(sync: sync, kept: kept)
        let library = Library(sync: sync, access: access, kept: KeptPlans(folder: folder.appending(path: "Listan")))
        let redraws = Redraws(access: access, library: library, folder: folder.appending(path: "Ritas om"), kept: kept)
        redraws.pause = 0.02
        return (sync, redraws)
    }
    func clear() {
        for key in ["login", "installation"] { keychain.save(String?.none, key) }
        try? FileManager.default.removeItem(at: folder)
    }
}

/// The web with everything in place. What it draws is there from the moment it is asked, for whoever looks for it.
nonisolated(unsafe) var office = "konto-1", drawn: [Int] = []
let web: @Sendable (Web.Call) -> Web.Answer? = { call in
    switch (call.method, call.path) {
    case ("POST", "/api/auth/login"): return .init(json: #"{"success":true}"#)
    case ("POST", "/api/app/v1/devices"): return .init(status: 201, json: #"{"token":"v1.\#(office)","office":{"id":"\#(office)","name":"\#(office)"}}"#)
    case ("PUT", "/api/app/v1/devices/this"): return .init(json: #"{"token":null}"#)
    case ("POST", "/api/app/v1/session"): return .init(json: #"{"expiresAt":"2099-01-01T00:00:00Z"}"#)
    case ("GET", "/api/auth/session"): return .init(json: #"{"role":"user"}"#)
    case ("GET", _) where call.path.hasPrefix("/api/app/v1/scans?"): return .init(json: #"{"scans":[],"total":0,"next":null}"#)
    case ("GET", _) where call.path.hasPrefix("/api/images?kind=generated"):
        return .init(json: #"{"items":[\#(drawn.reversed().map { #"{"id":\#($0),"file_path":"generated/\#($0).png","created_at":"2026-12-26T10:00:00Z","source_upload_id":41}"# }.joined(separator: ","))]}"#)
    case ("GET", _) where call.path.hasPrefix("/api/images?"): return .init(json: #"{"items":[]}"#)
    case ("POST", "/api/upload"): return .init(json: #"{"item":{"id":41}}"#)
    case ("POST", "/api/convert"):
        drawn = [90 + asked().count]
        return .init(json: begins + "data: {\"type\":\"done\",\"savedImageId\":\(drawn[0]),\"savedImagePath\":\"generated/\(drawn[0]).png\"}\n\n", headers: stream)
    case ("POST", "/api/review-generation"), ("POST", "/api/save-generation"), ("POST", "/api/image-label"): return .init()
    default: return .no(404, "not_found")
    }
}
nonisolated let stream = ["Content-Type": "text/event-stream"], begins = "data: {\"type\":\"status\",\"message\":\"Ritar om planritningen\"}\n\n"
/// The questions that cost credits.
nonisolated func asked() -> [Web.Call] { Web.calls.filter { $0.path == "/api/convert" } }
nonisolated func words(_ call: Web.Call) -> String { String(decoding: call.body, as: UTF8.self) }

func until(_ what: String, line: Int = #line, _ done: () -> Bool) async {
    for _ in 0..<400 {
        if done() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    check(false, "waited in vain: \(what)", line: line)
}

extension Redraws {
    /// What has become of the first floor of the first home: "ready 91".
    var step: String {
        switch houses.first?.floors.first?.step {
        case .waits: "waits"
        case .drawing: "drawing"
        case .ready(let plan): "ready \(plan.id)"
        case .failed(let why): "failed \(why)"
        case .approving, .approved: "approved"
        case nil: "gone"
        }
    }
}

extension Redraws.Floor {
    var isDrawn: Bool { if case .ready = step { true } else { false } }
}

let picture = OldPicture(jpeg: Data("en gammal ritning".utf8))

/// A phone where somebody is signed in, and nothing has been asked yet.
func newPhone() async throws -> (phone: Phone, sync: Sync, redraws: Redraws) {
    (office, drawn, Web.answer) = ("konto-1", [], web)
    let phone = Phone(), (sync, redraws) = phone.open()
    try await sync.signIn(email: "a@b.se", password: "x")
    redraws.allow()
    Web.forgetCalls()
    return (phone, sync, redraws)
}

RitbyAPI.session = RitbyAPI.makeSession(answeredBy: [Web.self])

// From a picture to a plan among the others.
var (phone, sync, redraws) = try await newPhone()
try redraws.start([picture], address: "Ekvägen 4")
await until("it is drawn") { redraws.step == "ready 91" }
check(asked().count == 1 && words(asked()[0]).contains("en gammal ritning") && words(asked()[0]).contains("Ekvägen 4"), "asked once, with the picture and the address")
// It was not right: once more, with what was wrong in mind.
try await redraws.drawAgain(redraws.houses[0].floors[0].id, comment: "Balkongen saknas")
await until("it is drawn again") { redraws.step == "ready 92" }
check(asked().count == 2 && words(asked()[1]).contains("Balkongen saknas"), "only because somebody asked for it")
redraws.approve(redraws.houses[0].floors[0].id)
await until("the office has heard it") { Web.calls.contains { $0.path == "/api/save-generation" } && redraws.houses.isEmpty }
phone.clear()

// The line is cut when the web has begun, whatever the system calls it. The plan is looked for, and nobody pays for another.
for code in [URLError.Code.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost] {
    (phone, sync, redraws) = try await newPhone()
    Web.answer = { call in
        guard call.path == "/api/convert" else { return web(call) }
        drawn = [91]
        return .init(json: begins, headers: stream, cut: code)
    }
    try redraws.start([picture], address: nil)
    await until("it is found: \(code.rawValue)") { redraws.step == "ready 91" }
    check(asked().count == 1, "one plan and not two after \(code.rawValue): \(asked().count)")
    phone.clear()
}

// No line at all: nobody is drawing, so it waits and is asked for when the network is back.
(phone, sync, redraws) = try await newPhone()
Web.answer = { call in call.path == "/api/convert" ? nil : web(call) }
try redraws.start([picture], address: nil)
await until("it says why") { redraws.message != nil }
check(redraws.step == "waits", "it is this phone's turn: \(redraws.step)")
Web.answer = web
redraws.goOn()
await until("it goes on") { redraws.step.hasPrefix("ready") }
phone.clear()

// The app is closed in the middle. The next time it is opened the plan is looked for.
(phone, sync, redraws) = try await newPhone()
Web.answer = { call in call.path == "/api/convert" ? .init(isNever: true) : web(call) }
try redraws.start([picture], address: nil)
await until("the web is asked") { asked().count == 1 && redraws.step == "drawing" }
Web.answer = web
let opened = phone.open().redraws
check(opened.step == "drawing", "it is known that the web was asked")
opened.goOn()
try? await Task.sleep(for: .milliseconds(150))
check(opened.step == "drawing", "and that it has not come yet")
drawn = [91]
await until("it is found") { opened.step == "ready 91" }
check(asked().count == 1, "asked once: \(asked().count)")
phone.clear()

// No credits left, and a picture the web can make nothing of: in the web's own words, and not again by itself.
(phone, sync, redraws) = try await newPhone()
Web.answer = { call in call.path == "/api/convert" ? .init(status: 402, json: #"{"message":"Krediterna är slut."}"#) : web(call) }
try redraws.start([picture], address: nil)
await until("it says why") { redraws.step == "failed Krediterna är slut." }
redraws.goOn()
try? await Task.sleep(for: .milliseconds(100))
check(asked().count == 1 && redraws.asking == 1, "it waits for the person")
Web.answer = { call in call.path == "/api/convert" ? .init(json: "data: {\"type\":\"error\",\"message\":\"Bilden är för suddig.\"}\n\n", headers: stream) : web(call) }
redraws.tryAgain(redraws.houses[0].floors[0].id)
await until("and again") { redraws.step == "failed Bilden är för suddig." }
check(asked().count == 2, "once for each time somebody pressed")
phone.clear()

// A house with two floors: one plan each, that the office keeps together.
(phone, sync, redraws) = try await newPhone()
try redraws.start([picture, picture], address: nil)
await until("both are drawn") { redraws.houses.first?.floors.allSatisfy(\.isDrawn) == true }
check(asked().count == 2 && words(asked()[0]).contains(#""position":0"#) && words(asked()[1]).contains(#""position":1"#), "the lowest first")
check(Set(asked().compactMap { words($0).firstMatch(of: /"run":"([0-9a-f]+)"/)?.1 }).count == 1, "in one house")
phone.clear()

// No picture leaves the phone before somebody has said yes, and it is asked for anew when somebody has signed out.
(phone, sync, redraws) = try await newPhone()
let pictures = { Web.calls.filter { ["/api/upload", "/api/convert"].contains($0.path) } }
await sync.signOut()
redraws.forbid()
try redraws.start([picture], address: "Ekvägen 4")
await until("somebody has to sign in") { redraws.message == "Logga in så ritas den om." }
try await sync.signIn(email: "a@b.se", password: "x")
redraws.goOn()
await until("and to say yes") { redraws.message == "Tryck för att fortsätta" }
check(pictures().isEmpty && redraws.step == "waits" && !phone.open().redraws.isAllowed, "nothing has been sent")
redraws.allow()
await until("then it goes") { redraws.step == "ready 91" }
check(phone.open().redraws.isAllowed, "and it is not asked again")
phone.clear()

// Another office signs in while an old drawing waits. It does not see it, does not pay for it, and its yes is its own.
(phone, sync, redraws) = try await newPhone()
Web.answer = { call in call.path == "/api/upload" ? nil : web(call) }
try redraws.start([picture], address: "Ekvägen 4")
await until("it waits for a network") { redraws.message != nil }
// Signed out by the web, and not by hand.
sync.use(nil)
(office, Web.answer) = ("konto-2", web)
try await sync.signIn(email: "b@c.se", password: "x")
Web.forgetCalls()
check(redraws.houses.isEmpty && !redraws.isAllowed, "the other office is asked for itself")
redraws.allow()
let two = phone.open()
two.redraws.goOn()
try? await Task.sleep(for: .milliseconds(150))
check(pictures().isEmpty && redraws.houses.isEmpty && two.redraws.houses.isEmpty, "nothing of the first one's is sent, also when the app has been closed")
sync.use(nil)
office = "konto-1"
try await sync.signIn(email: "a@b.se", password: "x")
check(redraws.step == "waits" && !redraws.isAllowed, "it is there again")
redraws.allow()
await until("and goes") { redraws.step == "ready 91" }
phone.clear()

print("RedrawCheck: OK")
exit(0)
