import SwiftUI
import UIKit

@main
struct ScannerApp: App {
    @State private var workspace = Workspace.onThisPhone()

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
            ContentView(workspace: workspace)
                .modifier(KeepsInSync(sync: workspace.sync))
        }
    }
}
