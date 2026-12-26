import Foundation
import Observation

/// Everything the pages share. One for the whole app.
@Observable
final class Workspace {
    /// The phone has the sensor that a scan needs. Everything else in the app is the same without it, and nothing in it leads to a no.
    let canScan: Bool
    /// Whose phone it is, and what is scanned and waits to be sent.
    let sync: Sync
    /// The way in to the web's own routes and pages.
    let access: WebAccess
    /// The office's plans and scans.
    let library: Library
    /// Old drawings on their way to becoming plans.
    let redraws: Redraws
    /// The paper that is on its way to its place among the plans.
    let landing = Landing()
    let logo: OfficeLogo

    init(
        sync: Sync, redrawsFolder: URL = Redraws.usualFolder, kept: UserDefaults = .standard, plans: KeptPlans = KeptPlans(),
        logo: OfficeLogo? = nil, canScan: Bool = true
    ) {
        (self.sync, self.canScan) = (sync, canScan)
        self.logo = logo ?? OfficeLogo(sync: sync)
        access = WebAccess(sync: sync, kept: kept)
        library = Library(sync: sync, access: access, kept: plans)
        redraws = Redraws(access: access, library: library, folder: redrawsFolder, kept: kept)
    }
}

/// The web's own routes and pages ask for a cookie. Whoever signed in with e-mail has one. A phone with a login of its own has
/// none, and is lent one that lasts for a short while: so a phone that the office has disconnected is soon out here as well.
@Observable
final class WebAccess {
    /// The web lets this phone in to scans and to nothing else, for it is older than this. Then nothing is shown that needs more.
    private(set) var isClosed: Bool
    /// The web has pages made to be shown in the app. Known from the first time the list has been fetched.
    private(set) var hasPages: Bool

    /// For whoever asks for something that `isClosed` keeps away.
    static let closedWords = "Det går inte att rita om från appen än. Gör det på webben så länge."

    @ObservationIgnored private let sync: Sync
    @ObservationIgnored private let kept: UserDefaults
    @ObservationIgnored private var borrowed: (login: Login, until: Date)?

    private enum Key {
        static let isClosed = "webIsClosed"
        static let hasPages = "webHasPages"
    }

    init(sync: Sync, kept: UserDefaults) {
        (self.sync, self.kept) = (sync, kept)
        isClosed = kept.bool(forKey: Key.isClosed)
        hasPages = kept.bool(forKey: Key.hasPages)
    }

    /// Asks the web for something. Every call to a route that is not under /api/app/v1 goes through here.
    func ask<Answer>(_ what: (RitbyAPI) async throws -> Answer) async throws -> Answer {
        let (login, api) = try await open()
        do {
            return try await what(api)
        } catch let failure as APIFailure where failure.needsLogin {
            guard login.token != nil else {
                sync.loginRanOut(login, failure.message)
                throw failure
            }
            // The cookie ran out before we thought.
            borrowed = nil
            return try await what(open().api)
        }
    }

    /// The cookies that the web's own pages want, for a `WKWebView`. Ask again now and then while a page is open.
    func cookies() async throws -> [HTTPCookie] {
        let (login, _) = try await open()
        return HTTPCookieStorage.shared.cookies(for: login.server) ?? []
    }

    /// Where a page of the web lies.
    func page(_ path: String) -> URL { URL(string: path, relativeTo: sync.login?.server ?? sync.server)!.absoluteURL }

    /// Told by the library, that asks first.
    func learn(hasPages: Bool) {
        let hasPages = hasPages && !isClosed
        if self.hasPages != hasPages { self.hasPages = hasPages }
        kept.set(hasPages, forKey: Key.hasPages)
    }

    private func open() async throws -> (login: Login, api: RitbyAPI) {
        guard let login = sync.login else { throw APIFailure(status: 401, code: "signed_out", message: "Logga in först.") }
        let api = RitbyAPI(server: login.server, token: login.token)
        if login.token == nil {
            set(isClosed: false)
        } else if borrowed?.login != login || borrowed!.until < .now.addingTimeInterval(120) {
            do {
                borrowed = (login, try await api.borrowSession())
                set(isClosed: false)
            } catch let failure as APIFailure {
                if failure.needsLogin { sync.loginRanOut(login, failure.message) }
                if failure.isOlderWeb { set(isClosed: true) }
                throw failure
            }
        }
        return (login, api)
    }

    private func set(isClosed: Bool) {
        if self.isClosed != isClosed { self.isClosed = isClosed }
        kept.set(isClosed, forKey: Key.isClosed)
    }
}

/// The office's plans, finished ones and scans, and first of all what has been saved here and is on its way there. One list, with
/// the newest first.
@Observable
final class Library {
    private(set) var homes: [Home] = []
    /// The office's own have come. Until then `homes` has only what is on this phone, as when nobody is signed in.
    private(set) var isFetched = false
    /// How many credits the office has left. Nil when it has none to count down from, or when the web does not say.
    private(set) var creditsLeft: Int?
    /// Why the list is not there, or may be old, in words to show as they are.
    private(set) var trouble: String?

    @ObservationIgnored private let sync: Sync
    @ObservationIgnored private let access: WebAccess
    @ObservationIgnored private var finished: [ImageRow] = []
    /// From a web that has no list of scans for the app.
    @ObservationIgnored private var oldScans: [ImageRow] = []
    @ObservationIgnored private var isAdministrator = false
    @ObservationIgnored private var expected: [Int: Plan] = [:]
    /// Taken away since the app was opened.
    @ObservationIgnored private var gone: Set<Int> = []
    @ObservationIgnored private var round = 0
    /// The list and the pictures on the phone's disk.
    @ObservationIgnored private let kept: KeptPlans
    /// The list as it was last time. It stands in until the office has told of everything.
    @ObservationIgnored private var before: [Plan] = []
    @ObservationIgnored private var isWhole = false
    /// Scanned with this phone, by the numbers they have at the office: it draws them itself, see `Plan.drawing`.
    @ObservationIgnored private var own: [Int: Outbox.Waiting] = [:]

    init(sync: Sync, access: WebAccess, kept: KeptPlans) {
        (self.sync, self.access, self.kept) = (sync, access, kept)
        Task {
            guard sync.login != nil else { return await kept.forget() }
            let plans = await kept.plans()
            guard sync.login != nil else { return }
            for plan in plans where own[plan.id] == nil { own[plan.id] = plan.own }
            if !isWhole { before = plans }
            putTogether()
        }
    }

    /// The list, as it is at the office now. Without a network it stays as it was.
    func refresh() async {
        guard sync.login != nil else { return forget() }
        round += 1
        let round = round
        await sync.refresh()
        guard round == self.round, sync.login != nil else { return }
        // The scans are there first, and are shown while the rest is fetched.
        if sync.scans != nil {
            isFetched = true
            putTogether()
        }
        let hasNoList = sync.hasNoList
        do {
            let (rows, scans, role) = try await access.ask { api in
                async let rows = api.finishedPlans()
                async let scans = hasNoList ? api.scansAsBefore() : []
                async let role = api.role()
                return try await (rows, scans, role)
            }
            guard round == self.round, sync.login != nil else { return }
            (finished, oldScans, isAdministrator, trouble, isFetched, isWhole) = (rows, scans, role == "admin", nil, true, true)
            for row in rows { expected[row.id] = nil }
            putTogether()
        } catch {
            guard round == self.round, sync.login != nil else { return }
            // Scans alone are all that such a web gives, and nothing is wrong with that.
            if access.isClosed {
                (isFetched, isWhole) = (true, sync.scans != nil)
                putTogether()
            } else {
                trouble = error.words
            }
        }
        if sync.scans != nil || sync.hasNoList { access.learn(hasPages: !sync.hasNoList) }
    }

    /// Only the scans, which is a small question. The page asks it every now and then.
    func refreshScans() async { await sync.refresh() }

    /// The scans are others, here or at the office, whoever it was that asked for them.
    func hearScans() {
        putTogether()
        // Such a web tells of its scans only when it is asked for everything.
        if sync.hasNoList, sync.arrived.keys.contains(where: { id in !oldScans.contains { $0.id == id } }) { Task { await refresh() } }
    }

    /// The rest of the scans, which come a page at a time. For a search, that has to look through them all.
    func fetchAll() async {
        while sync.hasMore, !Task.isCancelled {
            let count = sync.scans?.count
            await sync.fetchMore()
            if sync.scans?.count == count { break }
        }
    }

    /// One more page, for whoever scrolls.
    var hasMore: Bool { sync.hasMore }
    func fetchMore() async { await sync.fetchMore() }

    func refreshCredits() async {
        guard let left = try? await access.ask({ try await $0.creditsLeft() }) else { return }
        creditsLeft = left
    }

    /// Nobody is signed in any more.
    func forget() {
        round += 1
        (isFetched, creditsLeft, trouble, finished, oldScans, isAdministrator, expected) = (false, nil, nil, [], [], false, [:])
        (before, isWhole, own) = ([], false, [:])
        putTogether()
        Task { [kept] in await kept.forget() }
    }

    /// Approved on this phone, and to be in the list at once. The web's own row takes its place when it comes.
    func expect(_ plan: Plan) {
        expected[plan.id] = plan
        putTogether()
    }

    func expectNoMore(_ id: Int) {
        expected[id] = nil
        putTogether()
    }

    /// Nil takes the address away. Every floor gets it, and the old drawings they were made from.
    func rename(_ home: Home, to address: String?) async throws {
        let here = home.floors.filter(\.isOnItsWay)
        for floor in here { if let scan = floor.own { try await sync.name(scan.file, address) } }
        if here.count == home.floors.count { return putTogether() }
        if home.floors.count == 1, let scan = scan(home.floors[0].id) {
            try await sync.rename(scan, to: address)
        } else {
            let ids = home.floors.filter { !$0.isOnItsWay }.flatMap { [$0.id] + ($0.originalId.map { [$0] } ?? []) }
            try await access.ask { try await $0.setAddress(address, of: ids) }
        }
        let named = Set(home.floors.map(\.id))
        for row in finished.indices where named.contains(finished[row].id) { finished[row].label = address }
        for row in oldScans.indices where named.contains(oldScans[row].id) { oldScans[row].label = address }
        for id in named { expected[id]?.address = address }
        putTogether()
    }

    func delete(_ plan: Plan) async throws {
        if plan.isOnItsWay, let scan = plan.own {
            await sync.discard(scan.file)
        } else if let scan = scan(plan.id), scan.canDelete {
            try await sync.delete(scan)
        } else if let filePath = plan.filePath {
            try await access.ask { try await $0.deletePlan(plan.id, filePath) }
        }
        gone.insert(plan.id)
        finished.removeAll { $0.id == plan.id }
        oldScans.removeAll { $0.id == plan.id }
        putTogether()
    }

    /// `thumb` or `sheet` of a plan. What has been fetched is kept.
    func picture(_ address: String) async -> Data? {
        if address.isEmpty { return nil }
        if let known = await kept.picture(address) { return known }
        // The scans' own pictures only want the phone's login. The rest want the cookie to be there.
        if address.hasPrefix("/api/image?"), (try? await access.cookies()) == nil { return nil }
        guard let data = await sync.picture(address) else { return nil }
        if sync.login != nil { await kept.keep(data, as: address) }
        return data
    }

    /// The old drawing that a plan was made from, as it was stored.
    func original(of plan: Plan) async -> Data? {
        guard let id = plan.originalId else { return nil }
        return await picture(ImageRow.address(of: id, .full))
    }

    private func scan(_ id: Int) -> Scan? { sync.scans?.first { $0.id == id } }

    private func putTogether() {
        let here = sync.queue.filter(\.isSaved).map { Plan($0) }
        var plans: [Int: Plan] = [:]
        var end = 0
        if sync.login != nil {
            let scans = sync.scans ?? []
            // A page that is not fetched yet may have scans in it that are newer than some of the plans. Those plans wait for it.
            end = isWhole && sync.hasMore ? scans.last?.id ?? 0 : 0
            plans = Dictionary(finished.map { ($0.id, Plan($0, mayDelete: isAdministrator)) }) { first, _ in first }
            for row in oldScans where plans[row.id] == nil { plans[row.id] = Plan(row, mayDelete: isAdministrator) }
            for scan in scans {
                var plan = Plan(scan)
                // A finished scan is in both lists.
                if let known = plans[scan.id] { (plan.isBegun, plan.originalId) = (known.isBegun, known.originalId) }
                plan.canDelete = plan.canDelete || (isAdministrator && !access.isClosed)
                plans[scan.id] = plan
            }
            if !isWhole { for plan in before where plans[plan.id] == nil && !gone.contains(plan.id) { plans[plan.id] = plan } }
            // Only a web that tells when a scan has been changed at the office: then its own picture is the right one.
            if !sync.hasNoList { for (id, scan) in own { plans[id]?.own = scan } }
            for (id, plan) in expected where plans[id] == nil && !gone.contains(id) { plans[id] = plan }
            for (id, scan) in sync.arrived {
                if plans[id] == nil, !gone.contains(id) {
                    // It has just got there, and the list is from before that.
                    var plan = Plan(scan)
                    (plan.id, plan.canDelete) = (id, false)
                    plans[id] = plan
                }
                plans[id]?.own = scan
                own[id] = scan
            }
        }
        let homes = Home.all(of: here + plans.values.filter { $0.id >= end }.sorted { $0.id > $1.id })
        guard self.homes != homes else { return }
        self.homes = homes
        if isWhole, sync.login != nil { Task { [kept] in await kept.keep(homes.flatMap(\.floors)) } }
    }
}
