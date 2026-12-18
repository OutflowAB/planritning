import SwiftUI

@main
struct ScannerApp: App {
    /// The icon's bronze (#8b7355), the same accent as the web app.
    private let accent = Color(red: 0x8B / 255, green: 0x73 / 255, blue: 0x55 / 255)

    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(accent)
        }
    }
}
