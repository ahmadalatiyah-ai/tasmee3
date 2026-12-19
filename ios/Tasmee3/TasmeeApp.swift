import SwiftUI

@main
struct TasmeeApp: App {
    @State private var opening = true
    @Environment(\.scenePhase) private var phase
    init() {
        Theme.registerFonts()
        Renames.migrate()
        Amal.migrate()
        Config.registerDefaults()
        assert(Config.defaults(#"{"defaults":{"fontSize":30,"showTashkeel":false,"appearance":"dark","textFont":"x","quranFont":"y"}}"#).count == 3
               && Config.defaults(#"{"defaults":{"fontSize":true}}"#).isEmpty)
        // What the recogniser hears for this reader's words (Session.HeardMemory), kept between runs.
        let kept = UserDefaults.standard.dictionary(forKey: "heardMemory") as? [String: [String]] ?? [:]
        Session.HeardMemory.map = kept.mapValues { Set($0) }
        Session.HeardMemory.changed = {
            UserDefaults.standard.set(Session.HeardMemory.map.mapValues { Array($0) }, forKey: "heardMemory")
        }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                #if DEBUG
                if Bench.asked { BenchView() } else { ContentView() }
                #else
                ContentView()
                #endif
                if opening { Opening { opening = false } }
            }
            .environment(\.layoutDirection, .rightToLeft)
            .onAppear { Occasions.applyLook() }
            .onChange(of: phase) { now in if now == .active { Outbox.shared.flush(); Occasions.applyLook(); Notices.schedule() } }
        }
    }
}
