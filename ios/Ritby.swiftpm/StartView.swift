import SwiftUI

/// The first page: a home that turns on the table, and the button that starts the scan. Under it the other thing one came to do.
struct StartView: View {
    let workspace: Workspace
    let onStart: () -> Void
    /// An old drawing instead of a home.
    let onRedraw: () -> Void
    let onSignIn: () -> Void
    /// A scan that was finished but never saved.
    let onOpenScan: (Outbox.Waiting) -> Void
    /// An old drawing that is being drawn, or that is done.
    let onOpenRedraw: (Redraws.House.ID) -> Void

    @Environment(\.dynamicTypeSize) private var textSize
    private var sync: Sync { workspace.sync }

    var body: some View {
        RitbyPage {
            RitbyHeader(name: sync.office ?? "Ritby") {
                if sync.login == nil {
                    Button("Logga in", action: onSignIn)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.ritbyInk)
                        .frame(minHeight: 44)
                }
            }
            RitbyHeading("Skanna en bostad")
                .padding(.top, 18)
            ShownHome()
                // The words and both buttons come first for whoever has set a very large text.
                .frame(minHeight: textSize.isAccessibilitySize ? 60 : 200, maxHeight: .infinity)
                .padding(.horizontal, -18)
            // One thing at a time, and most days nothing.
            Group {
                if let scan = sync.unsaved.first {
                    note("\(scan.name ?? "En skanning") är inte sparad än", { onOpenScan(scan) }) {
                        PaperAtAnySize { PlanSheet(home: .of(scan), address: scan.name ?? "", comesUp: false) }
                    }
                } else if let house = workspace.redraws.houses.first(where: \.asks) ?? workspace.redraws.houses.first {
                    note(words(for: house), { onOpenRedraw(house.id) }) { OldPaper(redraws: workspace.redraws, floor: house.floors[0].id) }
                } else if !sync.hasScanned {
                    Text("Gå långsamt längs väggarna och få med dörrar och fönster. Tryck på Klar när ni har gått hela varvet.")
                        .font(.body)
                        .foregroundStyle(Color.ritbySoft)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 24)
                }
            }
            .transition(.opacity)
            Button(action: onStart) { Label("Starta skanning", systemImage: "viewfinder") }
                .buttonStyle(.ritbyMain)
            if !workspace.access.isClosed {
                Button(action: onRedraw) { Label("Fota en gammal ritning", systemImage: "camera") }
                    .buttonStyle(.ritbyWords)
                    .padding(.top, 6)
            }
        }
        .animation(Motion.says, value: sync.unsaved.count)
    }

    private func words(for house: Redraws.House) -> String {
        let name = house.address ?? "Ritningen"
        if house.floors.contains(where: { if case .ready = $0.step { true } else { false } }) { return "\(name) är omritad" }
        return house.asks ? "\(name) blev inte klar" : "\(name) ritas om"
    }

    private func note(_ words: String, _ open: @escaping () -> Void, @ViewBuilder paper: () -> some View) -> some View {
        Button(action: open) {
            HStack(spacing: 14) {
                paper().frame(width: 38, height: 54).accessibilityHidden(true)
                Text(words)
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").foregroundStyle(Color.ritbySoft)
            }
            .foregroundStyle(Color.ritbyInk)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .padding(.bottom, 20)
    }
}

/// The photographed drawing, small.
struct OldPaper: View {
    let redraws: Redraws
    let floor: Redraws.Floor.ID
    var isBeingDrawn = false
    @State private var picture: UIImage?

    var body: some View {
        ZStack {
            if let picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .overlay { if isBeingDrawn { PassingLight() } }
                    .clipShape(.rect(cornerRadius: 2))
            } else {
                Color.clear
            }
        }
        .task(id: floor) {
            picture = await redraws.picture(of: floor).flatMap(UIImage.init(data:))?.byPreparingThumbnail(ofSize: CGSize(width: 480, height: 480))
        }
        .accessibilityHidden(true)
    }
}

/// A time as one says it: "nyss", "09.12", "i går", "18 december".
nonisolated enum When {
    static func words(for date: Date, now: Date = .now, calendar: Calendar = .current, withTime: Bool = false) -> String {
        let clock = date.formatted(.verbatim("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits)", timeZone: calendar.timeZone, calendar: calendar))
        if !withTime, abs(now.timeIntervalSince(date)) < 120 { return "nyss" }
        if calendar.isDate(date, inSameDayAs: now) { return withTime ? "I dag \(clock)" : clock }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: before) {
            return withTime ? "I går \(clock)" : "i går"
        }
        let isThisYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        var style = Date.FormatStyle(locale: Locale(identifier: "sv_SE"), calendar: calendar, timeZone: calendar.timeZone).day().month(.wide)
        if !isThisYear { style = style.year() }
        return date.formatted(style)
    }
}
