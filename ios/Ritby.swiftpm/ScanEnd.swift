import Foundation

/// Why a scan ended before anybody had pressed "Klar", or gave no plan although somebody had.
nonisolated enum ScanEnd: Equatable {
    case tooLarge, tooHot, lostItsPlace
    /// Somebody answered a call or opened another app. What the phone sees after that may not fit what it saw before.
    case leftTheApp
    /// Somebody pressed "Klar", and RoomPlan's finished room lacked most of what had been seen. The plan is as it was on the way.
    case notAll
    case noWalls
    case somethingElse

    /// Under the plan, when there is one.
    var words: String {
        switch self {
        case .tooLarge:
            ScanParts.anotherRoom ? "Skanningen blev för stor. Ta resten med Ett\u{a0}rum\u{a0}till."
                : "Skanningen blev för stor. Det som hann skannas är med. Skanna resten som en ny skanning."
        case .tooHot: "Telefonen blev för varm. Det som hann skannas är med."
        case .lostItsPlace: "Telefonen tappade bort var den var. Det som hann skannas är med."
        case .leftTheApp: "Skanningen avslutades när du lämnade Ritby. Det som hann skannas är med."
        case .notAll: "Allt blev inte färdigt. Se efter att alla rum är med."
        case .noWalls, .somethingElse: "Skanningen avbröts. Det som hann skannas är med."
        }
    }

    /// On a page of its own, when there is no plan to show. RoomPlan has words for its errors, but hardly Swedish ones.
    var page: (title: String, words: String) {
        switch self {
        case .tooLarge: ("Skanningen avbröts", "Bostaden är för stor för en skanning. Ta en del i taget.")
        case .tooHot: ("Skanningen avbröts", "Telefonen blev för varm. Låt den svalna och försök igen.")
        case .lostItsPlace: ("Skanningen avbröts", "Telefonen tappade bort var den var. Gå långsamt och försök igen.")
        case .leftTheApp: ("Skanningen avbröts", "Den avslutades när du lämnade Ritby.")
        case .noWalls: ("Inga väggar kom med", "Gå ett varv längs väggarna.")
        case .notAll, .somethingElse: ("Skanningen avbröts", "Ingen vägg hann komma med. Försök igen.")
        }
    }
}
