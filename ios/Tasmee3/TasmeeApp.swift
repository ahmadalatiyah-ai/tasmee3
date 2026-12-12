import SwiftUI

@main
struct TasmeeApp: App {
    init() { Theme.registerFonts() }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(.dark)
        }
    }
}
