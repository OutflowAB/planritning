import Foundation

// Two scans of the same floor as one sheet, with what has been said about each of them. Where the second one lies is found by
// ScanJoin, which knows of walls and rooms only.

extension SheetPlan {
    nonisolated struct Joined {
        var sheet: SheetPlan
        /// The pieces of wall that came with the second one, in the sheet's own measures, to show in another colour.
        var added: [(from: PlanPoint, to: PlanPoint)]

        /// As it lies on the page, with the balconies of both, and where the pieces lie there.
        var onPage: (page: SheetOnPage, added: [(from: PlanPoint, to: PlanPoint)]) {
            let seen = sheet.asScanned
            let (_, pieces) = SheetPlan.moved(seen.scan, with: added.map { [$0.from, $0.to] }) { $0.squaredToThePage }
            return (SheetOnPage(seen), pieces.map { ($0[0], $0[1]) })
        }
    }

    /// Where another scan may lie on this one, the likeliest first. Empty when it fits nowhere. Takes some hundredths of a second for a
    /// large home, so call it off the main thread.
    nonisolated func places(of second: SheetPlan) -> [ScanJoin.Place] {
        ScanJoin.find(second.asScanned.scan, on: asScanned.scan, floors: floors).places
    }

    /// With another scan joined to it. This one stays as it is, to the last number, and what is new is added. What nobody has seen is
    /// looked for anew, for what one of them missed the other may have found.
    nonisolated func joined(with second: SheetPlan, at place: ScanJoin.Place) -> Joined {
        let joined = ScanJoin.join(second.asScanned.scan, to: asScanned.scan, at: place)
        var sheet = SheetPlan(joined.plan, floors: floors + second.floors.map { $0.map(place.onFirst) })
        sheet.outdoors = outdoors
        for there in second.outdoors {
            var there = there
            there.outline = there.outline.map(place.onFirst)
            // A balcony that both have been told of is there once, as the first one has it.
            if !sheet.outdoors.contains(where: { $0.outline.surrounds(there.middle) || there.outline.surrounds($0.middle) }) { sheet.outdoors.append(there) }
        }
        return Joined(sheet: sheet, added: joined.added.map { piece in
            let wall = joined.plan.walls[piece.wall], along = (wall.end - wall.start).unit
            return (wall.start + along * piece.from, wall.start + along * piece.to)
        })
    }
}
