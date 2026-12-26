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
