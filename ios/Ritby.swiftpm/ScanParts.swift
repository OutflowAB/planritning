/// What has been added to the scanning, a line for each. One that is set to false is gone from the app, and the others work without it.
nonisolated enum ScanParts {
    /// The plan that grows on the camera's picture. Without it RoomPlan's own model stands there.
    static let growingPlan = true
    /// The line above "Klar" about a large home, a warm phone or a low battery.
    static let warnings = true
    static let lamp = true
    /// What nobody saw is dashed and asked about, balconies are drawn, and rooms are given other names.
    static let glass = true
    /// "En våning till", and a walk up the stairs that is divided by itself.
    static let floors = true
    /// "Ett rum till"
    static let anotherRoom = true
}
