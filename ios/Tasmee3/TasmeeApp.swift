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
        // Kuwait, 20 Dec 2026: maghrib between 17:00 and 17:20 there (14:00–14:20 UTC).
        assert({ let t = Sun.maghrib(noon: 1797757200, lat: 29.33, lon: 47.98) ?? 0; return t > 1797775200 && t < 1797776400 }())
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
