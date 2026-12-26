import Foundation

// What is said during a scan before RoomPlan stops by itself. RoomPlan gives no warning of its own: its instructions are about how
// one walks, and its errors come when the scan is over. Plain values in and one line out, so that it can be tried on a Mac.

/// Which line stands above "Klar" just now. Nearly always none. One for each scan.
nonisolated struct ScanLimits {
    // Rodan sets these after a test on a phone. All of them are guesses with a margin.

    /// Square metres. Apple: a home that is put together of several scans works best up to 2,000 square feet, 186 m² (WWDC23
    /// session 10192). When a single scan is stopped for its size Apple does not say. This is a fifth less.
    static let largeArea = 150.0
    /// Seconds. Apple advises against single scans over five minutes (WWDC22 session 10127). A home that needs only a little
    /// more than that must not be nagged at, so this is twice as long.
    static let longTime = 600.0
    /// The third of iOS's four levels: "system performance may be impacted" (NSProcessInfo.h). RoomPlan stops with
    /// `deviceTooHot` somewhere above it. How long after is not known.
    static let hot = ProcessInfo.ThermalState.serious
    /// A part of a full battery. A scan of ten minutes uses only some of it, but the phone has to last the visit as well.
    static let lowBattery = 0.15
    /// Seconds. Long enough to be read by someone who looks at the wall and not at the words.
    static let staysFor = 12.0

    enum Notice: Equatable {
        case largeHome, longScan, hotPhone, lowBattery

        var words: String {
            switch self {
            case .largeHome: "Stor bostad. Tryck på Klar när rummet är färdigt\(Self.rest)."
            case .longScan: "Du har skannat länge. Tryck på Klar när rummet är färdigt\(Self.rest)."
            case .hotPhone: "Telefonen är varm. Gör klart rummet och tryck på Klar."
            case .lowBattery: "Lite batteri kvar. Ladda gärna först."
            }
        }
        /// "Ett rum till" is where one goes on.
        private static var rest: String { ScanParts.anotherRoom ? ", så tar du resten sedan" : "" }
    }

    private var hasAskedBattery = false
    private var hasSaidHot = false
    /// Large and long ask for the same thing, so only one of them is ever said.
    private var hasSaidLarge = false
    private var shown: (notice: Notice, since: Double)?

    /// Asked about once a second while the scan is going on. `seconds` is from `ContinuousClock`, which goes on when the phone sets
    /// its clock right. `area` is nil for as long as nobody knows it. `battery` goes from 0 to 1, and is nil when the phone is being
    /// charged or does not say.
    mutating func notice(after seconds: Double, heat: ProcessInfo.ThermalState, area: Double?, battery: Double?) -> Notice? {
        // Only when the camera has just come up. In the middle of a scan it is too late to charge.
        if !hasAskedBattery {
            hasAskedBattery = true
            if let battery, battery < Self.lowBattery { shown = (.lowBattery, seconds) }
        }
        // The phone's own trouble first. A line about the size can wait for its turn.
        if !hasSaidHot, heat.rawValue >= Self.hot.rawValue {
            hasSaidHot = true
            shown = (.hotPhone, seconds)
        }
        // Also gone if the time has gone backwards.
        if let shown, (0..<Self.staysFor).contains(seconds - shown.since) { return shown.notice }
        shown = nil
        if !hasSaidLarge {
            // A small home that takes a long time is not called large.
            let isLarge = (area ?? 0) >= Self.largeArea
            if isLarge || seconds >= Self.longTime {
                hasSaidLarge = true
                shown = (isLarge ? .largeHome : .longScan, seconds)
            }
        }
        return shown?.notice
    }
}

#if canImport(UIKit)
import SwiftUI
import UIKit

/// The line itself, on the camera's picture beside the small plan. One for each scan: give it the scan's own identity.
struct SaysInTime: View {
    /// Square metres so far.
    let area: () -> Double?
    /// Pressed "Klar", so there is nothing more to say.
    let isOver: Bool
    @State private var notice: ScanLimits.Notice?

    var body: some View {
        ZStack {
            if let notice, !isOver {
                Text(notice.words)
                    .font(.callout)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: notice)
        .sensoryFeedback(.impact(weight: .light), trigger: notice) { _, now in now != nil }
        .onChange(of: notice) { if let notice { AccessibilityNotification.Announcement(notice.words).post() } }
        .task {
            var limits = ScanLimits()
            let begun = ContinuousClock.now, battery = Self.battery
            while !Task.isCancelled {
                notice = limits.notice(after: begun.duration(to: .now) / .seconds(1), heat: ProcessInfo.processInfo.thermalState, area: area(), battery: battery)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Nil when it is being charged, or when the phone does not say.
    private static var battery: Double? {
        let phone = UIDevice.current
        // Off by default, and without it the level is -1 (UIDevice.h).
        phone.isBatteryMonitoringEnabled = true
        defer { phone.isBatteryMonitoringEnabled = false }
        return phone.batteryState == .unplugged && phone.batteryLevel >= 0 ? Double(phone.batteryLevel) : nil
    }
}
#endif
