import SwiftUI

/// The first page: a home that turns on the table, and the button that starts the scan.
struct StartView: View {
    let sync: Sync
    let onStart: () -> Void
    let onSignIn: () -> Void
    /// To the scans that wait.
    let onShowWaiting: () -> Void

    var body: some View {
        RitbyPage {
            RitbyHeader(name: sync.office ?? "Ritby", says: sync.login == nil ? nil : says) {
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
                .frame(minHeight: 200, maxHeight: .infinity)
                .padding(.horizontal, -12)
            if !sync.queue.isEmpty {
                Button(action: onShowWaiting) {
                    HStack {
                        Text(sync.queue.count == 1 ? "En skanning är inte skickad än" : "\(sync.queue.count) skanningar är inte skickade än")
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").foregroundStyle(Color.ritbySoft)
                    }
                    .font(.body)
                    .foregroundStyle(Color.ritbyInk)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 14)
            } else {
                Text("Gå långsamt längs väggarna och få med dörrar och fönster. Tryck på Klar när du har gått hela varvet.")
                    .font(.body)
                    .foregroundStyle(Color.ritbySoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 24)
            }
            Button(action: onStart) { Label("Starta skanning", systemImage: "viewfinder") }
                .buttonStyle(.ritbyMain)
        }
    }

    private var says: String? {
        sync.inStep.map { "Synkad \(When.words(for: $0))" }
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
