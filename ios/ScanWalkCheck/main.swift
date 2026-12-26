import Foundation
import RoomPlan

// Checks what becomes of a scan that does not end with "Klar" and a finished room. It reads RoomPlan's own types, so it is built for
// Mac Catalyst: ios/checks.sh ScanWalkCheck. The camera itself can only be tried on a phone.

func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        print("FAIL (line \(line)): \(message)")
        exit(1)
    }
}

@main struct Check {
    static func main() async throws {
        let root = URL(filePath: CommandLine.arguments[1]), drafts = root.appending(path: "Utkast")
        func left() async -> [ScanDraft] { await DraftFolder(folder: drafts).leftOvers().map(\.draft) }
        func walk() -> ScanWalk { ScanWalk(draft: DraftKeeper(in: DraftFolder(folder: drafts), pause: 0)) }
        func wait() async { try? await Task.sleep(for: .milliseconds(60)) }

        var maker = RoomMaker()
        maker.room("kitchen", 0, 0, 4, 3)
        let kitchen = try maker.made()
        maker.room("bedroom", 4, 0, 3, 3)
        let home = try maker.made(), nothing = try RoomMaker().made()
        check(ScanPlan(capturedRoom: home).walls.count == 8 && ScanPlan(capturedRoom: home).doors.count == 2, "the made-up rooms are read as rooms")

        // What is said under the plan, out of RoomPlan's own surfaces.
        let facts = HomeFacts(of: home, as: ScanPlan(capturedRoom: home))
        check(facts.rooms == 1 && facts.hasKitchen && abs(facts.area! - 21) < 0.01 && abs(facts.height! - 2.4) < 0.001, "one room and a kitchen, 21 m², 2.4 m: \(facts)")
        var stairs = RoomMaker()
        stairs.room("kitchen", 0, 0, 4, 3)
        stairs.room("bedroom", 0, 0, 4, 3, floor: 2.7)
        let both = try stairs.made()
        check(HomeFacts(of: both, as: ScanPlan(capturedRoom: both)).area == nil, "two storeys on each other have no area")

        // What the scanning view does with RoomPlan's answers.
        typealias Failed = RoomCaptureSession.CaptureError
        func answer(_ room: CapturedRoom, _ error: (any Error)?) -> (room: CapturedRoom?, isFailure: Bool, end: ScanEnd?) {
            let walk = walk()
            var got: (CapturedRoom?, Bool) = (nil, false)
            let screen = RoomCaptureScreen(stopRequested: false, onFinish: { _ in })
            let coordinator = screen.makeCoordinator()
            (coordinator.onEndedEarly, coordinator.onLimitReached) = (walk.whenEnded, { walk.ended(Failed.exceedSceneSizeLimit) })
            coordinator.onFinish = { if case .success(let room) = $0 { got = (room, false) } else { got = (nil, true) } }
            coordinator.captureView(didPresent: room, error: error)
            return (got.0, got.1, walk.end)
        }
        check(answer(home, nil).room != nil && answer(home, nil).end == nil, "an ordinary scan has no reason")
        check(answer(home, Failed.exceedSceneSizeLimit).room?.walls.count == 8 && answer(home, Failed.exceedSceneSizeLimit).end == .tooLarge, "too large, and said so")
        for (error, end) in [(Failed.deviceTooHot, ScanEnd.tooHot), (.worldTrackingFailure, .lostItsPlace), (.internalError, .somethingElse)] {
            let got = answer(home, error)
            if ScanParts.keepsWhatWasSeen { check(got.room?.walls.count == 8 && got.end == end, "\(error) keeps the room and says why") }
            else { check(got.isFailure, "\(error) is a failure, as before") }
        }
        check(answer(nothing, Failed.deviceTooHot).isFailure, "without a wall there is nothing to keep")

        // The same view for whoever asks for nothing that is new, as the app did before: only the size limit keeps a scan, and only it is
        // called that.
        func before(_ error: (any Error)?) -> (gave: Bool, wasTooLarge: Bool) {
            var got = (gave: false, wasTooLarge: false)
            let screen = RoomCaptureScreen(stopRequested: false, onFinish: { if case .success = $0 { got.gave = true } }, onLimitReached: { got.wasTooLarge = true })
            screen.makeCoordinator().captureView(didPresent: home, error: error)
            return got
        }
        check(before(nil) == (true, false) && before(Failed.exceedSceneSizeLimit) == (true, true), "a finished scan, and one that grew too large")
        for error in [Failed.deviceTooHot, .worldTrackingFailure, .internalError] { check(before(error) == (false, false), "\(error) is a failure, and not a matter of size") }

        // Switched off, there is RoomPlan's own answer and nothing else, as before.
        guard ScanParts.keepsWhatWasSeen else {
            for (answer, walls, end) in [(Result<CapturedRoom, any Error>.success(kitchen), 4 as Int?, nil as ScanEnd?), (.success(nothing), nil, .noWalls), (.failure(Failed.deviceTooHot), nil, .tooHot)] {
                let one = walk()
                one.saw(home)
                check(one.best(of: answer)?.walls.count == walls && one.end == end && !one.hasPlan, "what RoomPlan gave, and nothing instead of it")
            }
            print("ScanWalkCheck: OK, and what had been seen is not kept")
            exit(0)
        }

        // What comes of it: RoomPlan's room, or else what it had found until then.
        var one = walk()
        one.saw(kitchen)
        check(one.best(of: .success(home))?.walls.count == 8 && one.end == nil, "RoomPlan's own room is the best there is")
        one = walk()
        one.saw(home)
        check(one.best(of: .failure(Failed.deviceTooHot))?.walls.count == 8 && one.end == .tooHot, "an error without a room")
        one = walk()
        one.saw(home)
        check(one.best(of: .success(nothing))?.walls.count == 8 && one.end == .somethingElse, "an empty answer after eight walls")
        one = walk()
        check(one.best(of: .success(nothing)) == nil && one.end == .noWalls, "nothing was ever found")
        one = walk()
        check(one.best(of: .failure(Failed.worldTrackingFailure)) == nil && one.end == .lostItsPlace, "an error before the first wall")

        // An answer with one wall of the eight, whatever ended the scan: the home that was walked is kept, and nothing is said to be there
        // that is not.
        var bit = RoomMaker()
        bit.wall((0, 0), (4, 0))
        let wall = try bit.made()
        one = walk()
        one.saw(home)
        check(one.best(of: .success(wall))?.walls.count == 8 && one.end == .notAll, "most of the home is gone from the answer")
        for (error, end) in [(Failed.worldTrackingFailure, ScanEnd.lostItsPlace), (.deviceTooHot, .tooHot)] {
            one = walk()
            one.saw(home)
            one.ended(error)
            check(one.best(of: .success(wall))?.walls.count == 8 && one.end == end, "and after \(error)")
        }
        one = walk()
        one.saw(home)
        check(one.best(of: .success(kitchen))?.walls.count == 8, "a room of the two is not enough either")
        // Two walls that were one: the answer is right.
        var twice = RoomMaker()
        twice.room("kitchen", 0, 0, 4, 3)
        twice.room("bedroom", 4, 0, 3, 3)
        twice.wall((4.1, 0), (4.1, 3))
        one = walk()
        one.saw(try twice.made())
        check(one.best(of: .success(home))?.walls.count == 8 && one.end == nil, "what RoomPlan has put right is not lost")
        one = walk()
        one.saw(wall)
        check(one.best(of: .success(wall))?.walls.count == 1 && one.end == nil, "one wall is what there is when no more was ever seen")

        // A later look that has lost most of it takes nothing away, neither here nor on the disk.
        await wait()
        try? FileManager.default.removeItem(at: drafts)
        one = walk()
        one.saw(home)
        await wait()
        one.saw(wall)
        await wait()
        check(one.room?.walls.count == 8 && one.best(of: .failure(Failed.worldTrackingFailure))?.walls.count == 8, "the home is still there")
        let after = await left()
        check(after.map { $0.floors[0].walls.count } == (ScanParts.drafts ? [8] : []), "and so it is in the draft: \(after.map { $0.floors.map(\.walls.count) })")

        // Switched off, the scan goes on when one comes back, as before.
        guard ScanParts.endsWhenLeft, ScanParts.drafts else {
            one = walk()
            one.saw(kitchen)
            one.hold { _ in check(ScanParts.drafts, "no time is asked for when nothing is written") }
            one.saw(home)
            check((ScanWalk().whenSeen == nil) == !ScanParts.watches && one.isCut == ScanParts.endsWhenLeft && one.room?.walls.count == (ScanParts.endsWhenLeft ? 4 : 8), "what is seen after a visit to another app")
            await wait()
            let after = await left()
            check(after.isEmpty != ScanParts.drafts, "the draft: \(after.count)")
            await one.finish()
            print("ScanWalkCheck: OK, and the app was left with something switched off")
            exit(0)
        }

        // The app is left in the middle. What is seen after that is not trusted, and the first reason stays.
        await wait()
        try FileManager.default.removeItem(at: drafts)
        one = walk()
        one.saw(kitchen)
        one.saw(home)
        // iOS is asked for time, and gets it back when the draft is on the disk and not before.
        var asked: [Bool] = [], drafted: [ScanDraft] = [], walls: [Int] = []
        one.hold { isAsking in
            asked.append(isAsking)
            let files = (try? FileManager.default.contentsOfDirectory(at: drafts, includingPropertiesForKeys: nil)) ?? []
            walls = files.compactMap { try? JSONDecoder().decode(ScanDraft.self, from: Data(contentsOf: $0)).floors[0].walls.count }
        }
        check(asked == [true], "time is asked for at once")
        one.saw(kitchen)
        for _ in 0..<200 where asked.count < 2 { try? await Task.sleep(for: .milliseconds(5)) }
        drafted = await left()
        check(asked == [true, false] && walls == [8], "and is given back: \(asked), \(walls)")
        check(drafted.count == 1 && drafted[0].floors[0].walls.count == 8, "the newest is on the disk as soon as the app is left")
        check(drafted[0].surfaces?.map(\.count) == [2], "with the ground of both rooms")
        check(one.isCut, "and it is known that it was")
        one.cut()
        one.ended(Failed.worldTrackingFailure)
        check(one.end == .leftTheApp && one.best(of: .failure(Failed.worldTrackingFailure))?.walls.count == 8, "what follows from it is not the reason")
        await one.finish()
        drafted = await left()
        check(drafted.isEmpty, "no draft beside a scan that is kept")
        // Nothing had been found when it was left.
        one = walk()
        one.hold()
        one.cut()
        check(one.best(of: .success(nothing)) == nil && one.end == .leftTheApp, "left before the first wall")
        print("ScanWalkCheck: OK")
        exit(0)
    }
}
