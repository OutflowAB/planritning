import SwiftUI
import UIKit

@main
struct ScannerApp: App {
    @State private var sync = Sync(outbox: Outbox(), about: .thisOne)

    init() {
        // The large titles are light, like the headings on the other pages. The bar itself is left as the system
        // has it, or it would lose its glass.
        UINavigationBar.appearance().largeTitleTextAttributes = [
            .font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 36, weight: .light)),
            .foregroundColor: UIColor(Color.ritbyInk),
        ]
    }

    var body: some Scene {
        WindowGroup {
            ContentView(sync: sync)
                .modifier(KeepsInSync(sync: sync))
        }
    }
}
