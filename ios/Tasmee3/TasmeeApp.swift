import SwiftUI

@main
struct TasmeeApp: App {
    @State private var opening = true
    init() {
        Theme.registerFonts()
        Renames.migrate()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                ContentView()
                if opening { Opening { opening = false } }
            }
            .environment(\.layoutDirection, .rightToLeft)
            .onAppear { Look.saved.apply() }
        }
    }
}
