import Foundation
import Observation

/// A photographed drawing that is ready to be sent.
nonisolated struct OldPicture {
    var jpeg: Data
    /// What was wrong with it, for one that was used anyway.
    var note: String?
}

/// Old drawings that become new plans. The web draws them, which takes a minute or two each. The pictures and how far each
/// has come lie on the phone's disk: one may leave the page, or the app, and find the plan when one comes back.
@Observable
final class Redraws {
    nonisolated enum Step: Codable, Equatable {
        /// It is this phone's turn: the picture has not been sent, or it is to be drawn once more.
        case waits
        /// The web has been asked. Asked again it would draw two.
        case drawing(since: Date)
        /// For the person to look at.
        case ready(Drawn)
        /// Why, in words to show as they are. It waits for the person, who may try again.
        case failed(String)
        /// The person has said that it is right. The office hears it as soon as there is a network.
        case approving(Drawn)
        case approved(Drawn)
    }

    nonisolated struct Floor: Codable, Identifiable, Equatable {
        var id = UUID()
        var step = Step.waits
        /// The picture as the office has it.
        var originalId: Int?
        /// What the last plan lacked, for the next one to put right.
        var comment: String?
        /// What the phone had against the picture, when it was used anyway. The web is told, if it can hear it.
        var note: String?
    }

    /// One home: a drawing, or one for each floor with the lowest first.
    nonisolated struct House: Codable, Identifiable, Equatable {
        var id = UUID()
        var address: String?
        var startedAt = Date.now
        var floors: [Floor]
        /// Keeps the floors together at the office.
        var run = String(UUID().uuidString.lowercased().replacing("-", with: "").prefix(12))
        /// The office that was signed in when it was begun. Nil when nobody was, or on a web that does not say.
        var office: String?

        func group(of floor: Floor) -> FloorGroup? {
            guard floors.count > 1, let place = floors.firstIndex(where: { $0.id == floor.id }) else { return nil }
            return FloorGroup(run: run, position: place, total: floors.count)
        }
        var isBusy: Bool { floors.contains { if case .waits = $0.step { true } else if case .drawing = $0.step { true } else { false } } }
        /// Every floor is approved, so it lies among the plans. It stays on the disk until the office has heard it.
        var isDone: Bool { floors.allSatisfy { if case .approving = $0.step { true } else if case .approved = $0.step { true } else { false } } }
        /// Something for the person to look at or to try again.
        var asks: Bool { floors.contains { if case .ready = $0.step { true } else if case .failed = $0.step { true } else { false } } }
    }

    /// The newest first. One leaves the list when all its floors are approved. Those of another office are not shown, and nothing is
    /// done with them, until that office signs in again.
    var houses: [House] { all.filter { !$0.isDone && !access.isAnother($0.office) } }
    private var all: [House] = []
    /// What the web says about the one that is drawn now: "Ritar om planritningen".
    private(set) var says: String?
    /// The one that is drawn now.
    private(set) var current: Floor.ID?
    /// How much of its picture has been sent, 0 to 1. Nil when nothing is being sent.
    private(set) var sent: Double?
    /// Why nothing happens although something waits, in words to show as they are.
    private(set) var message: String?
    /// Homes that may be given more floors. The web wants to know how many they are before it draws the first.
    private(set) var growing: Set<House.ID> = []
    /// How many homes have something to look at.
    var asking: Int { houses.count(where: \.asks) }
    /// How long a plan has taken lately, for a line that shows how far it has come. Nil before the first.
    var usualSeconds: Double? {
        let known = (kept.array(forKey: Self.durations) as? [Double] ?? []).sorted()
        return known.isEmpty ? nil : known[known.count / 2]
    }

    /// Somebody has said yes to the pictures being sent to a supplier of AI (App Review Guidelines, 5.1.2). No picture leaves the phone
    /// before that. It counts until somebody signs out, and for one office.
    var isAllowed: Bool { yes.map { $0.isEmpty || !access.isAnother($0) } ?? false }
    /// The office it was said for, and empty where the web does not say.
    private var yes: String?

    @ObservationIgnored private let access: WebAccess
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let kept: UserDefaults
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var isSettling = false
    /// When each of `growing` no longer is that.
    @ObservationIgnored private var endings: [House.ID: Task<Void, Never>] = [:]
    /// Told when the web is asked and when it has answered, so that the phone can be asked for time.
    @ObservationIgnored var onWorking: (Bool) -> Void = { _ in }

    static let usualFolder = URL.applicationSupportDirectory.appending(path: "Ritas om")
    private static let durations = "redrawSeconds"
    private enum Key {
        static let isAllowed = "redrawIsAllowed", office = "redrawIsAllowedFor"
    }
    /// The web gives itself five minutes. What has not come by then never will.
    private static let longest = 360.0
    /// Between the questions whether a plan has come, when the answer itself was lost.
    @ObservationIgnored var pause = 5.0

    init(access: WebAccess, library: Library, folder: URL, kept: UserDefaults) {
        (self.access, self.library, self.folder, self.kept) = (access, library, folder, kept)
        if kept.bool(forKey: Key.isAllowed) { yes = kept.string(forKey: Key.office) ?? "" }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        all = files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(House.self, from: Data(contentsOf: $0)) }
            .sorted { $0.startedAt > $1.startedAt }
        for house in houses(all) { for floor in house.floors { if case .approving(let plan) = floor.step { library.expect(Plan(plan, in: house, from: floor)) } } }
    }

    // MARK: - What the person does

    func allow() {
        yes = access.office ?? ""
        kept.set(true, forKey: Key.isAllowed)
        kept.set(access.office, forKey: Key.office)
        goOn()
    }

    /// When somebody signs out. Whoever signs in next is asked for themselves, and it is how one takes back what one has allowed.
    func forbid() {
        yes = nil
        for key in [Key.isAllowed, Key.office] { kept.removeObject(forKey: key) }
    }

    /// The pictures of one home, the lowest floor first, ready to be sent (`PaperPicture`). They are on the disk when this comes back.
    /// The address may be given now or while they are drawn, see `rename`.
    @discardableResult
    func start(_ pictures: [OldPicture], address: String?) throws -> House.ID {
        let house = House(address: address, floors: pictures.map { Floor(note: $0.note) }, office: access.office)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (floor, picture) in zip(house.floors, pictures) { try picture.jpeg.write(to: place(of: floor.id, "jpg"), options: .atomic) }
            try write(house)
        } catch {
            erase(house)
            throw error
        }
        all.insert(house, at: 0)
        goOn()
        return house.id
    }

    /// For a few seconds from now the home may be given another floor. Its picture is sent meanwhile, so hardly any time is lost.
    func waitForMore(_ house: House.ID, seconds: Double = 7) {
        growing.insert(house)
        endings[house]?.cancel()
        endings[house] = Task {
            guard (try? await Task.sleep(for: .seconds(seconds))) != nil else { return }
            growing.remove(house)
        }
    }

    /// Somebody is photographing the next floor. The home waits for as long as that takes, until `waitForMore` or `add`.
    func holdOn(_ house: House.ID) { endings[house]?.cancel() }

    /// More floors for a home that is `growing`, the lowest first. They come above the others, or below them. Where it is too late for
    /// that they are a home of their own at the same address. Says which home they are in.
    func add(_ pictures: [OldPicture], to house: House.ID, below: Bool) throws -> House.ID {
        guard let place = all.firstIndex(where: { $0.id == house }), growing.contains(house) else {
            return try start(pictures, address: all.first { $0.id == house }?.address)
        }
        let floors = pictures.map { Floor(note: $0.note) }
        var grown = all[place]
        grown.floors.insert(contentsOf: floors, at: below ? 0 : grown.floors.count)
        do {
            for (floor, picture) in zip(floors, pictures) { try picture.jpeg.write(to: self.place(of: floor.id, "jpg"), options: .atomic) }
            try write(grown)
        } catch {
            for floor in floors { try? FileManager.default.removeItem(at: self.place(of: floor.id, "jpg")) }
            throw error
        }
        all[place] = grown
        // There may be yet another.
        waitForMore(house)
        goOn()
        return house
    }

    /// Another picture of a floor that the web could make nothing of.
    func replace(_ floor: Floor.ID, with picture: OldPicture) throws {
        guard case .failed? = self.floor(floor)?.step else { return }
        try picture.jpeg.write(to: place(of: floor, "jpg"), options: .atomic)
        change(floor) { ($0.step, $0.originalId, $0.note) = (.waits, nil, picture.note) }
        goOn()
    }

    /// Goes on with what waits. When the app comes to the front, when the web has answered again, and when somebody has signed in.
    func goOn() {
        settle()
        isWanted = true
        guard !isRunning, all.contains(where: \.isBusy) else { return }
        isRunning = true
        Task {
            while isWanted {
                isWanted = false
                await work()
            }
            (isRunning, current, says) = (false, nil, nil)
        }
    }

    /// The picture of the old drawing.
    func picture(of floor: Floor.ID) -> Data? { try? Data(contentsOf: place(of: floor, "jpg")) }

    /// The old drawing laid out as on the new sheet, so that the two can be drawn over each other. Nil when the answer
    /// was lost on the way: then `picture(of:)` is what there is to compare with.
    func before(of floor: Floor.ID) -> Data? { try? Data(contentsOf: place(of: floor, "before")) }

    /// The finished plan, large.
    func sheet(of plan: Drawn) async -> Data? { await library.picture(ImageRow.address(of: plan.id, .full)) }

    /// The plan is right. It lies among the office's plans from this moment, and the office hears it when there is a network.
    func approve(_ floor: Floor.ID) {
        guard let house = house(with: floor), let one = self.floor(floor), case .ready(let plan) = one.step else { return }
        library.expect(Plan(plan, in: house, from: one))
        change(floor) { $0.step = .approving(plan) }
        settle()
    }

    /// The plan is not right: it is drawn again from the same picture, with what was wrong in mind.
    func drawAgain(_ floor: Floor.ID, comment: String) async throws {
        guard case .ready(let plan)? = self.floor(floor)?.step else { return }
        do {
            try await access.ask { try await $0.sendBack(plan, comment: comment) }
        } catch let failure as APIFailure where failure.status == 404 && !failure.isOlderWeb {
            // It is gone already, as when the answer to the same question was lost.
        }
        try? FileManager.default.removeItem(at: place(of: floor, "before"))
        change(floor) { ($0.step, $0.comment) = (.waits, comment) }
        goOn()
    }

    /// For one that failed.
    func tryAgain(_ floor: Floor.ID) {
        guard case .failed? = self.floor(floor)?.step else { return }
        change(floor) { $0.step = .waits }
        goOn()
    }

    func rename(_ house: House.ID, to address: String?) {
        guard let place = all.firstIndex(where: { $0.id == house }) else { return }
        all[place].address = address
        try? write(all[place])
    }

    /// Takes the home away from the phone. What is approved stays at the office.
    func discard(_ house: House.ID) {
        if let house = all.first(where: { $0.id == house }) { erase(house) }
    }

    // MARK: - The work

    /// Tells the office of what has been approved. By itself, for a drawing that is being made must not hold it up.
    private func settle() {
        guard !isSettling else { return }
        isSettling = true
        Task {
            var isAny = false
            for floor in houses(all).flatMap(\.floors) {
                guard case .approving(let plan) = floor.step, let house = house(with: floor.id) else { continue }
                do {
                    try await access.ask { api in
                        try await api.approve(plan)
                        // The plan is safe by now, whatever comes of its name.
                        if let address = house.address { try? await api.setAddress(address, of: [plan.id] + (floor.originalId.map { [$0] } ?? [])) }
                    }
                    change(floor.id) { $0.step = .approved(plan) }
                    isAny = true
                } catch let failure as APIFailure where !failure.isUnreadable && !failure.needsLogin && (400..<500).contains(failure.status) && failure.status != 429 {
                    // Somebody has taken it away at the office. Then the person has to know.
                    library.expectNoMore(plan.id)
                    change(floor.id) { $0.step = .failed(failure.message) }
                } catch {
                    // Tried again with the rest, see `goOn`.
                    break
                }
            }
            for house in all where house.floors.allSatisfy({ if case .approved = $0.step { true } else { false } }) { erase(house) }
            isSettling = false
            if isAny { await library.refresh() }
        }
    }

    /// One at a time, the oldest first, for as long as there is something to do and somebody to ask.
    private func work() async {
        message = nil
        guard access.isSignedIn else {
            message = Self.signIn
            return
        }
        while let (house, floor) = next() {
            (current, says) = (floor.id, nil)
            if house.office == nil, let place = all.firstIndex(where: { $0.id == house.id }) {
                all[place].office = access.office
                try? write(all[place])
            }
            do {
                if case .drawing(let since) = floor.step {
                    try await look(for: floor, since: since)
                } else {
                    try await draw(floor, in: house)
                }
            } catch let failure as APIFailure where failure.needsLogin {
                message = Self.signIn
                return
            } catch let failure as APIFailure where !failure.isUnreadable && (400..<500).contains(failure.status) && failure.status != 429 {
                // The web's own words about this very picture.
                change(floor.id) { $0.step = .failed(failure.message) }
            } catch {
                message = access.isClosed ? WebAccess.closedWords : error.words
                return
            }
        }
        if !isAllowed, houses(all).contains(where: \.isBusy) { message = "Tryck för att fortsätta" }
    }
    private static let signIn = "Logga in så ritas den om."

    private func houses(_ all: [House]) -> [House] { all.filter { !access.isAnother($0.office) } }

    private func next() -> (House, Floor)? {
        for house in houses(all).reversed() {
            for floor in house.floors {
                switch floor.step {
                // Sent already, so there is only the answer to fetch.
                case .drawing: return (house, floor)
                case .waits: if isAllowed { return (house, floor) }
                case .ready, .failed, .approving, .approved: continue
                }
            }
        }
        return nil
    }

    private func draw(_ floor: Floor, in house: House) async throws {
        guard let picture = picture(of: floor.id) else {
            change(floor.id) { $0.step = .failed("Bilden finns inte kvar i telefonen. Fotografera ritningen igen.") }
            return
        }
        onWorking(true)
        let sending = Sending { self.sent = $0 }
        defer {
            onWorking(false)
            sending.end()
            sent = nil
        }
        // Stored first, by itself: it is by its number that the plan is found, should the answer be lost.
        var original = floor.originalId
        if original == nil {
            original = try await access.ask { try await sending.followed($0).storeOriginal(picture) }
            change(floor.id) { $0.originalId = original }
        }
        while growing.contains(house.id) { try await Task.sleep(for: .milliseconds(200)) }
        // The lowest first: one that came below it meanwhile goes before it, and this one's picture is stored already.
        if let first = next()?.1, first.id != floor.id { return }
        // It may have been given floors since, or been thrown away.
        guard let original, let house = self.house(with: floor.id), let floor = self.floor(floor.id) else { return }

        let since = Date.now
        // Written before the web is asked, also for when the app is closed in the middle.
        change(floor.id) { $0.step = .drawing(since: since) }
        // The web has begun, whatever becomes of the line after that. Then it is never asked again.
        var isHeard = false
        do {
            try await access.ask { api in
                for try await one in sending.followed(api).draw(picture, original: original, group: house.group(of: floor), comment: floor.comment, address: house.address, note: floor.note) {
                    if !isHeard { sending.end() }
                    isHeard = true
                    switch one {
                    case .says(let words): says = words
                    case .failed(let why): change(floor.id) { $0.step = .failed(why) }
                    case .done(let plan, let before):
                        if let before { try? before.write(to: place(of: floor.id, "before"), options: .atomic) }
                        remember(Date.now.timeIntervalSince(since))
                        change(floor.id) { $0.step = .ready(plan) }
                    }
                }
            }
        } catch where isHeard {
            // It draws on, see `look`.
        } catch let failure as APIFailure where !(failure.isUnreadable && failure.status >= 500) {
            // A clear no, before anything was drawn.
            change(floor.id) { $0.step = .waits }
            throw failure
        } catch where sending.isUnfinished {
            // The line was cut before the web had the whole question, so nobody is drawing. What the error is called says nothing: "not
            // connected to the internet" is also what one hears when the network goes in the middle of the answer.
            change(floor.id) { $0.step = .waits }
            throw error
        } catch {
            // The line was cut, as when the phone was put away. The web draws on, see `look`.
        }
    }

    /// The web was asked, and its answer never came. The plan turns up among the others when it is done.
    private func look(for floor: Floor, since: Date) async throws {
        guard let original = floor.originalId else { return change(floor.id) { $0.step = .waits } }
        while case .drawing? = self.floor(floor.id)?.step {
            if let plan = try await access.ask({ try await $0.drawn(from: original) }) {
                return change(floor.id) { $0.step = .ready(plan) }
            }
            // Said only after a look, for the phone may have been away for an hour.
            if Date.now.timeIntervalSince(since) > Self.longest {
                return change(floor.id) { $0.step = .failed("Ritningen blev inte klar. Försök igen.") }
            }
            try await Task.sleep(for: .seconds(pause))
        }
    }

    private func remember(_ seconds: Double) {
        let known = kept.array(forKey: Self.durations) as? [Double] ?? []
        // A slice of an array cannot be kept: the app would stop here.
        kept.set(Array((known + [seconds]).suffix(8)), forKey: Self.durations)
    }

    // MARK: - On the disk

    private func house(with floor: Floor.ID) -> House? { all.first { $0.floors.contains { $0.id == floor } } }
    private func floor(_ id: Floor.ID) -> Floor? { house(with: id)?.floors.first { $0.id == id } }

    /// Nothing happens to one that has been thrown away meanwhile.
    private func change(_ id: Floor.ID, _ how: (inout Floor) -> Void) {
        for house in all.indices {
            guard let floor = all[house].floors.firstIndex(where: { $0.id == id }) else { continue }
            how(&all[house].floors[floor])
            try? write(all[house])
        }
    }

    private func place(of id: UUID, _ kind: String) -> URL { folder.appending(path: "\(id).\(kind)") }
    private func write(_ house: House) throws { try JSONEncoder().encode(house).write(to: place(of: house.id, "json"), options: .atomic) }

    private func erase(_ house: House) {
        all.removeAll { $0.id == house.id }
        endings.removeValue(forKey: house.id)?.cancel()
        growing.remove(house.id)
        for file in house.floors.flatMap({ [place(of: $0.id, "jpg"), place(of: $0.id, "before")] }) + [place(of: house.id, "json")] {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

/// Follows a picture on its way out. The system counts for itself how much of a question that has gone.
private final class Sending {
    private let tells: (Double?) -> Void
    private var watch: Task<Void, Never>?
    private let question = Question()

    /// Written from wherever the system makes it.
    private nonisolated final class Question: @unchecked Sendable {
        private let lock = NSLock()
        private var made: URLSessionTask?
        var task: URLSessionTask? {
            get { lock.withLock { made } }
            set { lock.withLock { made = newValue } }
        }
    }

    init(_ tells: @escaping (Double?) -> Void) { self.tells = tells }

    /// What is asked with this one next is what is followed.
    func followed(_ api: RitbyAPI) -> RitbyAPI {
        end()
        question.task = nil
        watch = Task {
            while !Task.isCancelled {
                if let task = question.task, task.countOfBytesExpectedToSend > 0 {
                    tells(Double(task.countOfBytesSent) / Double(task.countOfBytesExpectedToSend))
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        var api = api
        api.onTask = { [question] in question.task = $0 }
        return api
    }

    func end() {
        watch?.cancel()
        tells(nil)
    }

    /// It is known for certain that a part of it never left the phone.
    var isUnfinished: Bool { question.task.map { $0.countOfBytesSent == 0 || $0.countOfBytesSent < $0.countOfBytesExpectedToSend } ?? true }
}

nonisolated extension Plan {
    /// Approved on this phone just now. The sheet has been seen, so it is there at once.
    init(_ drawn: Drawn, in house: Redraws.House, from floor: Redraws.Floor) {
        let sheet = ImageRow.address(of: drawn.id, .full)
        self.init(
            id: drawn.id, filePath: drawn.filePath, address: house.address, createdAt: .now, isScan: false, isFinished: true, isBegun: false,
            originalId: floor.originalId, canDelete: false, thumb: sheet, sheet: sheet
        )
    }
}
