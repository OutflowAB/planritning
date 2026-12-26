import Foundation

// Checks that a scan that was cut off is still there, by cutting it off: this program starts itself, lets itself write drafts, and
// is killed in the middle. No phone, no Xcode. Run it with ios/checks.sh ScanDraftCheck, which gives it a folder of its own.

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}

/// Nothing of the Mac's own.
nonisolated final class Settings: UserDefaults, @unchecked Sendable {
    override func object(forKey key: String) -> Any? { nil }
    override func string(forKey key: String) -> String? { nil }
    override func bool(forKey key: String) -> Bool { false }
    override func set(_ value: Any?, forKey key: String) {}
    override func removeObject(forKey key: String) {}
}

func home(_ walls: Int, _ shift: Double = 0) -> ScanPlan {
    ScanPlan(
        walls: (0..<walls).map { .init(start: PlanPoint(x: Double($0) + 0.12345, y: shift), end: PlanPoint(x: Double($0) + 0.9, y: 3.3333 + shift), thickness: nil) },
        doors: [.init(wall: 0, offset: 0.1, width: 0.8)], windows: [], openings: [],
        rooms: [.init(name: "Kök", center: PlanPoint(x: 1, y: 1), outline: nil)], objects: []
    )
}
extension DraftKeeper {
    func saw(_ plan: @escaping @MainActor () -> ScanPlan) { saw { .init(plans: [plan()]) } }
}

let root = URL(filePath: CommandLine.arguments[1]), drafts = root.appending(path: "Utkast"), queue = root.appending(path: "Skickas")
func files(_ folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
func open() -> Sync {
    Sync(outbox: Outbox(folder: queue), about: AboutPhone(name: "", model: "", systemVersion: "", appVersion: ""), kept: Settings(), keychain: Keychain(service: "utkastprov"), hasOwnServer: false)
}
func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

// The one that is killed: a scan of two floors that is written over and over.
if CommandLine.arguments.last == "write" {
    let keeper = DraftKeeper(in: DraftFolder(folder: drafts), pause: 0)
    keeper.name = "Ekvägen 4"
    var n = 0
    while true {
        n += 1
        keeper.saw { [n] in .init(plans: [home(60, Double(n)), home(40, Double(n))]) }
        try await Task.sleep(for: .microseconds(200))
    }
}

// At most once in every pause, and the plan is only made when it is to be written.
let folder = DraftFolder(folder: drafts)
var made = 0
let keeper = DraftKeeper(in: folder, pause: 0.1)
keeper.name = "Ekvägen 4"
func seen(_ plan: ScanPlan) -> ScanPlan { made += 1; return plan }
for n in 0..<50 { keeper.saw { seen(home(5, Double(n))) } }
await wait(60)
check(made == 1 && files(drafts).count == 1, "written \(made) times")
await wait(60)
keeper.saw { seen(home(6)) }
await wait(60)
check(made == 2 && files(drafts).count == 1, "again after the pause, in the same file")

// The app is left right after that: the last is written without a pause, also when another is being written.
keeper.saw { seen(home(7)) }
await keeper.sawLast { .init(plans: [seen(home(8))]) }
await wait(40)
check(await DraftFolder(folder: drafts).leftOvers().first?.draft.floors[0].walls.count == 8, "the last one is there at once")

// What is being scanned is not left over. The next time the app starts it is.
check(await folder.leftOvers().isEmpty, "the scan that is going on")
var sync = open()
await sync.keepLeftOvers(from: DraftFolder(folder: drafts))
check(files(drafts).isEmpty && sync.queue.count == 1, "one waiting scan and no draft")
check(sync.queue[0].isPartial && !sync.queue[0].isSaved && sync.queue[0].name == "Ekvägen 4", "partial, with its address, and it goes nowhere by itself")
check(sync.queue[0].label == nil, "a home with one floor says nothing about floors")
// The app was closed between the two steps: the draft is there although the scan already waits.
await DraftFolder(folder: drafts).write(ScanDraft(floors: [home(8)], name: "Ekvägen 4"), of: UUID())
sync = open()
await sync.keepLeftOvers(from: DraftFolder(folder: drafts))
check(sync.queue.count == 1 && files(drafts).isEmpty, "not twice")

// One more floor of a home was being scanned: it comes back as that floor of the same house, and the other one gets its name.
let house = House(), ground = try await sync.keep(scan: home(8, 7).jsonData(), roomPlan: nil, name: "Ekvägen 4", label: House(run: house.run).label(of: House.entrance), isPartial: false)
await DraftFolder(folder: drafts).write(ScanDraft(floors: [home(6)], name: "Ekvägen 4", beside: try JSONEncoder().encode(House.Label.Place(run: house.run, level: 51))), of: UUID())
sync = open()
await sync.keepLeftOvers(from: DraftFolder(folder: drafts))
let both = sync.queue.filter { $0.label?.house.run == house.run }
check(both.count == 2 && Set(both.compactMap(\.label?.floor)) == ["Entréplan", "Övervåning"], "\(both.map { $0.label?.floor ?? "no name" })")
check(both.first { $0.file == ground }?.isPartial == false && both.first { $0.file != ground }?.isPartial == true, "only the floor that was cut off is partial")
// The stairs were in the same scan: two sheets of one house, and one began on the lower.
await DraftFolder(folder: drafts).write(ScanDraft(floors: [home(9), home(10)], began: 0, name: "Alvägen 2"), of: UUID())
sync = open()
await sync.keepLeftOvers(from: DraftFolder(folder: drafts))
let stairs = sync.queue.filter { $0.name == "Alvägen 2" }.sorted { $0.label!.house.level < $1.label!.house.level }
check(stairs.map { $0.label?.floor } == ["Entréplan", "Övervåning"] && Set(stairs.map(\.label?.house.run)).count == 1 && stairs.map(\.scan.walls.count) == [9, 10], "two floors that belong together")
check(files(drafts).isEmpty, "and no draft is left")

// Glass that the scanner saw through is asked about on that sheet as on any other.
var glass = home(0)
let corners = [(0.0, 0.0), (5, 0), (5, 4), (0, 4)].map { PlanPoint(x: $0.0 + 0.0123456, y: $0.1 * 0.8765432) }
glass.walls = (0..<3).map { .init(start: corners[$0], end: corners[$0 + 1], thickness: nil) }
(glass.floor, glass.doors) = (corners, [])
for _ in 0..<2 {
    await DraftFolder(folder: drafts).write(ScanDraft(floors: [glass], name: "Glasgatan 1"), of: UUID())
    sync = open()
    await sync.keepLeftOvers(from: DraftFolder(folder: drafts))
    check(sync.queue.filter { $0.name == "Glasgatan 1" }.map(\.sheet.unseen) == [ScanParts.glass ? [3] : []], "the fourth side is asked about, on one sheet")
}

// RoomPlan gives the ground of each room by itself. All of it comes along, or a home of two rooms has the area of one.
let pieces = [corners, corners.map { PlanPoint(x: $0.x + 5, y: $0.y) }]
// Another scan than the one above, or it is taken for the same one.
glass.walls[0].thickness = 0.2
await DraftFolder(folder: drafts).write(ScanDraft(floors: [glass], surfaces: [pieces], name: "Golvgatan 2"), of: UUID())
sync = open()
await sync.keepLeftOvers(from: DraftFolder(folder: drafts))
let count = sync.queue.first { $0.name == "Golvgatan 2" }?.sheet.floors.count
check(count == (ScanParts.glass ? 2 : 1), "both pieces of the ground, or the first when only that goes in the file: \(count ?? 0)")

// Finished: it is gone, also when it was being written, and does not come back.
for n in 0..<200 {
    let keeper = DraftKeeper(in: folder, pause: 0)
    keeper.saw { home(5, Double(n)) }
    if n % 2 == 0 { await Task.yield() }
    await keeper.end()
    keeper.saw { home(9) }
    await keeper.sawLast { .init(plans: [home(9)]) }
}
await wait(100)
check(files(drafts).isEmpty, "\(files(drafts).count) came back")

// Too little to ask about, and files that are not ours.
let small = DraftKeeper(in: folder, pause: 0)
small.saw { home(2) }
await wait(50)
check(files(drafts).isEmpty, "two walls are no home")
try Data(#"{"version":1,"sc"#.utf8).write(to: drafts.appending(path: "\(UUID()).json"))
try Data("x".utf8).write(to: drafts.appending(path: "annat.txt"))
check(await DraftFolder(folder: drafts).leftOvers().isEmpty && files(drafts) == ["annat.txt"], "half a file is taken away, others are left alone")

// Nothing can be written: the scan goes on, and it is tried again although nothing is new.
let locked = root.appending(path: "Låst")
try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
let full = DraftKeeper(in: DraftFolder(folder: locked), pause: 0)
full.saw { home(5) }
await wait(50)
check(files(locked).isEmpty, "a full phone")
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path)
full.saw { home(5) }
await wait(50)
check(files(locked).count == 1, "written when it can be")

// Killed in the middle, over and over. What is on the disk is always whole.
var whole = 0
for round in 0..<20 {
    try? FileManager.default.removeItem(at: root)
    let app = Process()
    app.executableURL = URL(filePath: CommandLine.arguments[0])
    app.arguments = [root.path, "write"]
    try app.run()
    try await Task.sleep(for: .milliseconds(150 + round * 23))
    kill(app.processIdentifier, SIGKILL)
    app.waitUntilExit()
    let left = files(drafts).count { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
    let sync = open()
    await sync.keepLeftOvers(from: DraftFolder(folder: drafts))
    check(left <= 1 && sync.queue.count == left * 2, "round \(round): \(left) drafts became \(sync.queue.count) scans")
    check(sync.queue.allSatisfy { $0.isPartial && $0.name == "Ekvägen 4" && [40, 60].contains($0.scan.walls.count) }, "round \(round): whole, with the address")
    check(files(drafts).allSatisfy { !$0.hasSuffix(".json") || $0.hasPrefix(".") }, "round \(round): the draft is gone")
    whole += left
}
check(whole >= 15, "only \(whole) of 20 had come so far as to a draft")
print("ScanDraftCheck: OK (killed 20 times, \(whole) drafts, all whole)")
