/// What has been added to the scanning, a line for each. One that is set to false is gone from the app, and the others work without it.
/// With all of them false the camera does what it did before any of this: RoomPlan's own view, and its answer when "Klar" is pressed.
/// `OFF="glass floors" ios/checks.sh` runs the checks as if these were false, and `OFF=all` as if all of them were.
nonisolated enum ScanParts {
    /// The scan so far goes to the phone's disk every ten seconds, and is there the next time the app starts.
    static let drafts = true
    /// A scan that ended by itself is kept if it has walls, and so is what had been seen when RoomPlan gives nothing or far less.
    static let keepsWhatWasSeen = true
    /// Whoever leaves the app in the middle of a scan comes back to a finished one. Without it the camera goes on.
    static let endsWhenLeft = true
    /// The screen does not go dark while somebody walks.
    static let staysAwake = true
    /// The plan that grows on the camera's picture. Without it RoomPlan's own model stands there.
    static let growingPlan = true
    /// The line above "Klar" about a large home, a warm phone or a low battery.
    static let warnings = true
    static let lamp = true
    /// Rooms, square metres and height under the finished plan.
    static let facts = true
    /// The phone is asked where it is, and suggests the address. Without it one writes it.
    static let address = true
    /// What nobody saw is dashed and asked about, balconies are drawn, and rooms are given other names.
    static let glass = true
    /// "En våning till", and a walk up the stairs that is divided by itself.
    static let floors = true
    /// "Ett rum till"
    static let anotherRoom = true

    /// Somebody wants to know what RoomPlan has found on the way. Otherwise it is not asked.
    static var watches: Bool { drafts || keepsWhatWasSeen || growingPlan || warnings }
}
