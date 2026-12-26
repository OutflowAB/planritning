import Foundation
import Observation

nonisolated struct Login: Codable, Equatable {
    var server: URL
    /// Nil for someone who signed in with e-mail and password, whose login is a cookie.
    var token: String?
}

/// Keeps the phone and the office in step: who the phone belongs to, what waits to be sent, and the office's
/// scans. On the main actor, so the pages can show it as it is.
@Observable
final class Sync {
    /// Where Ritby is on the web.
    static let webApp = URL(string: "https://planritning.vercel.app")!

    /// Nil until the phone is connected. What is scanned meanwhile waits.
    private(set) var login: Login?
    /// Shown at the top of the pages. Nil on a web that cannot tell.
    private(set) var office: String?
    /// The office's own id, for what waits here to go to that office and to no other. Nil on a web that has only one.
    private(set) var officeId: String?
    private(set) var email: String
    /// Somebody has scanned with this phone, and knows how it is done.
    private(set) var hasScanned: Bool
    /// When the web last answered.
    private(set) var inStep: Date?

    /// The scans that are only on this phone, the newest first.
    private(set) var queue: [Outbox.Waiting] = []
    /// Finished, but nobody has pressed "Spara": the app was closed, or the phone rang.
    var unsaved: [Outbox.Waiting] { queue.filter { !$0.isSaved } }
    /// How many that go by themselves when they can.
    var waiting: Int { queue.count { $0.isSaved && $0.refusal == nil && !$0.asks && !isOthers($0) } }
    /// Made for another office than the one that is signed in now. It waits until that one signs in again.
    private func isOthers(_ scan: Outbox.Waiting) -> Bool { isAnother(scan.office) }
    /// Whether that is another office than the one that is signed in. A web that is older than this app has only one.
    func isAnother(_ office: String?) -> Bool { login != nil && !hasNoList && office != nil && office != officeId }
    /// Those that have reached the office since the app was opened, by their numbers there. The phone still has their drawings,
    /// and shows them until the web's own have been fetched.
    private(set) var arrived: [Int: Outbox.Waiting] = [:]
    /// Why something still waits, in words to show as they are.
    private(set) var message: String?

    /// The office's scans, the newest first. Nil until they have been fetched.
    private(set) var scans: [Scan]?
    /// A web that is older than this app has no list to give.
    private(set) var hasNoList = false
    private(set) var hasMore = false

    @ObservationIgnored private let outbox: Outbox
    @ObservationIgnored private let kept: UserDefaults
    @ObservationIgnored private let keychain: Keychain
    @ObservationIgnored private var about: AboutPhone
    /// Told when sending begins and ends, so that the phone can be asked for time to finish it.
    @ObservationIgnored var onSending: (Bool) -> Void = { _ in }
    @ObservationIgnored private let hasOwnServer: Bool
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var rest: Task<Void, Never>?
    @ObservationIgnored private var tag: String?
    @ObservationIgnored private var next: String?
    @ObservationIgnored private var pictures: [String: Data] = [:]

    /// The names version 1.0 used, so whoever is signed in there still is after the update.
    private enum Key {
        static let address = "webAppAddress"
        static let email = "webAppEmail"
        static let signedIn = "webAppSignedIn"
        static let office = "officeName"
        static let officeId = "officeId"
        static let hasScanned = "hasScanned"
    }

    /// Only a build of one's own can talk to a web of one's own.
    static var isOwnBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    init(outbox: Outbox, about: AboutPhone, kept: UserDefaults = .standard, keychain: Keychain = Keychain(), hasOwnServer: Bool = isOwnBuild) {
        self.outbox = outbox
        self.hasOwnServer = hasOwnServer
        self.about = about
        self.kept = kept
        self.keychain = keychain
        email = kept.string(forKey: Key.email) ?? ""
        (office, officeId) = (kept.string(forKey: Key.office), kept.string(forKey: Key.officeId))
        hasScanned = kept.bool(forKey: Key.hasScanned)
        login = keychain.load(Login.self, "login")
        // The keychain is still there when the app has been taken away and put back, and the settings are not. Whoever signs in leaves
        // an e-mail or the name of an office there. Then this is a new start, and nobody is signed in.
        if login != nil, email.isEmpty, office == nil, !kept.bool(forKey: Key.signedIn) {
            login = nil
            keychain.save(login, "login")
        }
        if login == nil, kept.bool(forKey: Key.signedIn) {
            login = Login(server: WebAppClient.address(from: address) ?? Self.webApp, token: nil)
            keychain.save(login, "login")
        }
        kept.removeObject(forKey: Key.signedIn)
    }

    /// Only somebody who runs a web of their own has written another address.
    var address: String {
        get { kept.string(forKey: Key.address) ?? "" }
        set { kept.set(newValue, forKey: Key.address) }
    }

    /// Where one signs in. In version 1.0 everybody wrote the address, and what was written wrong there must not follow along.
    var server: URL { (hasOwnServer ? WebAppClient.address(from: address) : nil) ?? Self.webApp }
    private var api: RitbyAPI? { login.map { RitbyAPI(server: $0.server, token: $0.token) } }

    // MARK: - Whose phone it is

    /// With the office's own account, the same as on the web.
    func signIn(email: String, password: String) async throws {
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let server = server
        try await WebAppClient(baseURL: server, session: RitbyAPI.session).login(email: email, password: password)
        self.email = email
        kept.set(email, forKey: Key.email)
        do {
            try await connect(to: server)
        } catch let failure as APIFailure where failure.code == "pairing_unavailable" || failure.isOlderWeb {
            // The web cannot give the phone a login of its own yet. The one it has works for a week. Whose it is has to be known first,
            // for something may wait here for another office.
            do {
                let me = try await RitbyAPI(server: server).me()
                call(me.office.name, me.office.id)
                (hasNoList, inStep) = (false, .now)
            } catch {
                call(nil, nil)
                hasNoList = (error as? APIFailure)?.isOlderWeb == true
            }
            use(Login(server: server, token: nil))
        }
    }

    /// With what the QR code gave, or with nothing for someone who has just signed in.
    func connect(to server: URL, with code: PairingCode? = nil) async throws {
        // The same id for as long as this phone lives, so that it does not turn up twice at the office.
        let installation = keychain.load(UUID.self, "installation") ?? UUID()
        guard keychain.save(installation, "installation") else {
            throw APIFailure(status: 0, code: "not_kept", message: "Telefonen kunde inte spara inloggningen. Starta om den och försök igen.")
        }
        let connection = try await RitbyAPI(server: server).connect(with: code, installation: installation, about: about)
        call(connection.office.name, connection.office.id)
        hasNoList = false
        use(Login(server: server, token: connection.token))
    }

    /// Takes the phone away from the office. What waits to be sent is kept.
    func signOut() async {
        if let api, api.token != nil { try? await api.disconnect() }
        let cookies = HTTPCookieStorage.shared
        cookies.cookies(for: login?.server ?? server)?.forEach(cookies.deleteCookie)
        Passing.clearAll()
        call(nil, nil)
        use(nil)
    }

    /// Also for someone who signed in with e-mail: `Login(server: base, token: nil)`. Nil forgets the login, not the scans.
    func use(_ login: Login?) {
        self.login = login
        keychain.save(login, "login")
        message = nil
        if login == nil { (scans, hasMore, tag, next, inStep, pictures, arrived) = (nil, false, nil, nil, nil, [:], [:]) }
        sendNow()
    }

    private func call(_ office: String?, _ id: String?) {
        (self.office, officeId) = (office, id)
        kept.set(office, forKey: Key.office)
        kept.set(id, forKey: Key.officeId)
    }

    private func askWhoseItIs() async {
        guard let api, let me = try? await api.me(), login?.token == api.token else { return }
        let isNew = officeId != me.office.id
        call(me.office.name, me.office.id)
        inStep = .now
        // Now it is known which of those that wait are this office's.
        if isNew { sendNow() }
    }

    // MARK: - What waits to be sent

    /// As soon as a scan is finished, before anybody has said what is to become of it. What comes back is what it is
    /// called in `queue` for as long as it is only here.
    func keep(scan: Data, roomPlan: Data?, name: String?, label: House.Label? = nil, isPartial: Bool = false) async throws -> String {
        let file = try await outbox.keep(scan: scan, roomPlan: roomPlan, name: name, label: label, isPartial: isPartial, office: login == nil ? nil : officeId)
        await count()
        hasScanned = true
        kept.set(true, forKey: Key.hasScanned)
        return file
    }

    /// When the person presses "Spara". It goes by itself from here on: now, when the network is back, or when somebody has signed in.
    func save(_ file: String) async throws {
        try await outbox.release(file, office: login == nil ? nil : officeId)
        await count()
        // What was said last was about another one.
        if login != nil { message = nil }
        sendNow()
    }

    func name(_ file: String, _ name: String?) async throws {
        try await outbox.name(file, name)
        await count()
    }

    /// Which floor of which house it is, and what that floor is called.
    func label(_ file: String, _ label: House.Label) async throws {
        try await outbox.label(file, label)
        await count()
    }

    /// What has been said about the scan since it was kept.
    func change(_ file: String, scan: Data) async throws {
        try await outbox.change(file, scan: scan)
        await count()
    }

    /// A quiet word about a scan that has not reached the office yet.
    func words(for scan: Outbox.Waiting) -> String {
        if scan.asks { return "Finns den redan på webben?" }
        if let why = scan.refusal { return why }
        if isOthers(scan) { return "Hör till ett annat kontor" }
        if login == nil { return "Väntar på att ni loggar in" }
        return message ?? "Sparas"
    }

    /// What lies in the queue, as it is now.
    func count() async {
        let (queue, plans) = await (outbox.waitingScans(), outbox.plans)
        // In the same moment, so that no plan is ever away from the list.
        for scan in self.queue {
            if let plan = plans[scan.file], arrived[plan] == nil { arrived[plan] = scan }
        }
        if self.queue != queue { self.queue = queue }
    }

    /// Throws away a scan that has not reached the office.
    func discard(_ file: String) async {
        await outbox.discard(file)
        await count()
    }

    /// When the app comes to the front, when the network is back, and for the button "Försök igen".
    func sendNow() {
        isWanted = true
        rest?.cancel()
        guard !isRunning else { return }
        isRunning = true
        Task {
            var pause = 5.0
            while isWanted {
                isWanted = false
                await count()
                guard let api else { continue }
                onSending(waiting > 0)
                await checkIn(with: api)
                guard waiting > 0, login != nil else {
                    onSending(false)
                    if login != nil { message = nil }
                    continue
                }

                // Also for what was finished during the call just now.
                onSending(true)
                let outcome = await outbox.sendAll(with: api, for: officeId, except: Set(queue.filter(isOthers).map(\.file)))
                onSending(false)
                await count()
                switch outcome {
                case .empty:
                    pause = 5
                    message = nil
                    inStep = .now
                    await refresh()
                    // One more round, to tell the office that nothing waits.
                    isWanted = true
                case .needsLogin(let why):
                    forget(api, why)
                case .later(let why, let asked):
                    if isWanted {
                        // The network came back, or somebody pressed, while this try was failing. What was wrong
                        // with it is not said about the next.
                        pause = 5
                        continue
                    }
                    message = why
                    let seconds = max(pause, asked)
                    let rest = Task { _ = try? await Task.sleep(for: .seconds(seconds)) }
                    self.rest = rest
                    await rest.value
                    pause = min(pause * 3, 300)
                    isWanted = true
                }
            }
            isRunning = false
        }
    }

    private func checkIn(with api: RitbyAPI) async {
        guard api.token != nil else { return }
        about.waiting = waiting
        do {
            if let token = try await api.checkIn(about), login?.token == api.token {
                login = Login(server: api.server, token: token)
                keychain.save(login, "login")
            }
            inStep = .now
        } catch let failure as APIFailure where failure.needsLogin {
            forget(api, failure.message)
        } catch {
            // Heard next time.
        }
    }

    /// Heard by whoever asked the web for something else than scans. What waits is kept, as always.
    func loginRanOut(_ login: Login, _ why: String) {
        guard self.login == login else { return }
        use(nil)
        message = why
    }

    /// Unless the phone has been connected anew in the meantime.
    private func forget(_ api: RitbyAPI, _ why: String) {
        guard login?.token == api.token else { return }
        use(nil)
        message = why
    }

    // MARK: - The office's scans

    /// Asks whether something has changed. Without a network the list stays as it was.
    func refresh() async {
        guard let api else { return }
        if office == nil || officeId == nil { await askWhoseItIs() }
        do {
            if let page = try await api.scans(since: tag), login?.token == api.token {
                (scans, next, hasMore, tag) = (page.scans, page.next, page.next != nil, page.tag)
            }
            (inStep, hasNoList) = (.now, false)
        } catch let failure as APIFailure where failure.needsLogin {
            forget(api, failure.message)
        } catch let failure as APIFailure where failure.isOlderWeb {
            // It has answered, though it has no list to give.
            (hasNoList, inStep) = (true, .now)
        } catch {
            // Asked again in a while.
        }
    }

    func fetchMore() async {
        guard let api, let after = next, let page = try? await api.scans(after: after), next == after else { return }
        // A plan that came in while the pages were turned would otherwise be there twice.
        let known = Set((scans ?? []).map(\.id))
        scans = (scans ?? []) + page.scans.filter { !known.contains($0.id) }
        (next, hasMore) = (page.next, page.next != nil)
    }

    func rename(_ scan: Scan, to name: String?) async throws {
        guard let api else { return }
        try await api.rename(scan, to: name)
        if let place = scans?.firstIndex(where: { $0.id == scan.id }), let name { scans?[place].title = name }
        tag = nil
        await refresh()
    }

    func delete(_ scan: Scan) async throws {
        guard let api else { return }
        try await api.delete(scan)
        scans?.removeAll { $0.id == scan.id }
        tag = nil
    }

    /// A picture of a plan. Its address changes with the plan, so a picture that has been fetched is never old.
    func picture(_ address: String) async -> Data? {
        if let known = pictures[address] { return known }
        guard let api, let data = try? await api.picture(address) else { return nil }
        if pictures.count > 200 { pictures = [:] }
        pictures[address] = data
        return data
    }
}
