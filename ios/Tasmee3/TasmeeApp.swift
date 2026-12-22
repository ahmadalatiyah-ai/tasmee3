import SwiftUI
import UserNotifications

@main
struct TasmeeApp: App {
    @State private var opening = true
    @Environment(\.scenePhase) private var phase
    init() {
        Theme.registerFonts()
        Renames.migrate()
        Amal.migrate()
        Config.registerDefaults()
        Config.watchWords()
        #if DEBUG
        Progress.tallyCheck()
        #endif
        assert(Streak.next(3, last: 9, today: 10) == 4 && Streak.next(3, last: 9, today: 9) == 3 && Streak.next(3, last: 9, today: 12) == 1 && Streak.live(3, last: 9, today: 11) == 0 && Streak.live(3, last: 9, today: 10) == 3)
        assert({ let m = Config.merged(#"{"v":1,"hijri":0,"notice":{"text":"a"},"later":[{"from":100,"set":{"hijri":1,"notice":null}},{"from":900,"set":{"hijri":2}}]}"#, now: 500)
                 return m.next == 900 && m.json.contains("\"hijri\":1") && !m.json.contains("\"text\"") }())
        assert(Config.older("1.0", than: "1.0.1") && Config.older("1.9", than: "1.10") && !Config.older("2.0", than: "1.9") && !Config.older("1.0", than: "1.0") && !Config.older("1.0", than: "x"))
        // Kuwait, 20 Dec 2026: maghrib between 17:00 and 17:20 there (14:00–14:20 UTC).
        assert({ let t = Sun.maghrib(noon: 1797757200, lat: 29.33, lon: 47.98) ?? 0; return t > 1797775200 && t < 1797776400 }())
        assert(Config.defaults(#"{"defaults":{"fontSize":30,"showTashkeel":false,"appearance":"dark","textFont":"x","quranFont":"y","strict":true}}"#).count == 4
               && Config.defaults(#"{"defaults":{"fontSize":true}}"#).isEmpty)
        assert(Notices.link("today.dua")?.absoluteString == "tasmee3://today?k=dua" && Notices.done("x", ["x"]))
        UNUserNotificationCenter.current().delegate = NoticeTaps.shared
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
            // (What still sizes itself by the system, such as fields and menus: as far as `Font.grown`.)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .onAppear { Occasions.applyLook() }
            .onChange(of: phase) { now in if now == .active { Config.registerDefaults(); Outbox.shared.flush(); Contribute.send(); Occasions.applyLook(); Notices.schedule() } }
        }
    }
}
