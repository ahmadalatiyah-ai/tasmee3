import SwiftUI

/// What the control panel sets for the apps without a new version (published/config, written by
/// admin/admin.js): {v, at, notice: {text, until}?, sections: [Section]?, hijri?, occasions?, doors: {groups, moved}?, userTexts?, off?, defaults?}. Kept on the phone, so
/// it holds offline. The same as android/…/core/Config.kt.
enum Config {
    struct Notice: Codable, Equatable {
        let text: String
        /// Milliseconds since 1970; shown until then. Nil: until it is taken down.
        var until: Double? = nil
        /// Not shown before then.
        var from: Double? = nil
    }
    /// The oldest version still fit to use, and where a newer one is.
    struct Min: Decodable { var ios: String? = nil; var iosUrl: String? = nil }
    struct HadithDay: Decodable { let title: String; var until: Double? = nil }
    struct File: Decodable {
        let v: Int
        var notice: Notice? = nil
        var sections: [Sections.Section]? = nil
        /// Days the Hijri date is moved from Umm al-Qura, set each month once the crescent is sighted.
        var hijri: Int? = nil
        /// The occasions of the year, in place of the app's own (occasions.json).
        var occasions: [Occasion]? = nil
        /// False: «نصوصي» and adding a text of one's own are hidden.
        var userTexts: Bool? = nil
        /// The doors of the narrations as the panel arranged them.
        var doors: Doors? = nil
        /// Features the panel switched off: "quiz", "hadith", "amal", "occasions", "reports", "accounts".
        /// A name alone is for both apps; "quiz@ios" is for this one only.
        var off: [String]? = nil
        var min: Min? = nil
        /// The narration the panel pinned as the day's.
        var hadithDay: HadithDay? = nil
        /// Captions of the tour by step id, in place of the app's own.
        var tour: [String: String]? = nil
        /// The app's own wording replaced: what the app says → what the panel wants said.
        var words: [String: String]? = nil
        var amal: AmalEdit? = nil
        var today: TodayEdit? = nil
        /// Reminders the panel adds: each at its time, on its weekdays (1 = Sunday; none = daily).
        var reminders: [Reminder]? = nil
        /// Theme colours by name (`Theme`), as "#RRGGBB"; taken at the next start.
        var colors: [String: Shade]? = nil
    }
    struct Reminder: Decodable {
        let title: String; var body: String? = nil
        /// Minutes after midnight (not given when `after` is).
        var time: Int? = nil
        /// Minutes after maghrib of that day: for a night's du'a, which begins at maghrib.
        var after: Int? = nil
        var days: [Int]? = nil
        /// What a tap opens: "today.dua", "today.ziyara", "amal", "hadith" or a text's title.
        var open: String? = nil
        /// Not given on a day it has already been opened.
        var unread: Bool? = nil
    }
    struct AmalEdit: Decodable { var off: [String]? = nil; var set: [AmalItem]? = nil }
    struct Shade: Decodable { var light: String? = nil; var dark: String? = nil }
    /// `hide`: "dua", "night", "ziyara". `extra`: a row more on a weekday (1 Sunday) or a Hijri date, or every day with neither.
    struct TodayEdit: Decodable {
        struct Row: Decodable { let label: String; let title: String; var weekday: Int? = nil; var m: Int? = nil; var d: Int? = nil }
        var hide: [String]? = nil
        var extra: [Row]? = nil
    }
    struct Doors: Decodable {
        struct Group: Decodable { let name: String; let cats: [String] }
        /// In place of the app's own groups (hadithGroups.json).
        var groups: [Group]? = nil
        /// Narrations moved to another door: title → door.
        var moved: [String: String]? = nil
    }

    private static let key = "config.json"

    /// Kept apart from `current`, which is decoded each time: every label on the screen asks here.
    private(set) static var words: [String: String] = [:]

    /// Makes every label the app writes go through `words`. Once, at start.
    static func watchWords() { object_setClass(Bundle.main, WordBundle.self) }

    /// The config as it stands at `now`: what was published, with each change the panel scheduled
    /// (`later: [{from, set}]`, `from` in ms) laid over it once its time has come. `next`: when the first one still to come is due.
    static func merged(_ json: String, now: Double) -> (json: String, next: Double) {
        guard var o = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let later = o["later"] as? [[String: Any]], !later.isEmpty else { return (json, .infinity) }
        var next = Double.infinity
        for e in later.sorted(by: { ($0["from"] as? Double ?? 0) < ($1["from"] as? Double ?? 0) }) {
            guard let from = e["from"] as? Double, let set = e["set"] as? [String: Any] else { continue }
            if from > now { next = min(next, from); continue }
            for (k, v) in set where k != "v" && k != "later" { if v is NSNull { o[k] = nil } else { o[k] = v } }
        }
        let out = (try? JSONSerialization.data(withJSONObject: o)).flatMap { String(data: $0, encoding: .utf8) }
        return (out ?? json, next)
    }

    private static var cache: (raw: String, next: Double, json: String, file: File?)?
    /// Goes up each time the config in force changes, for what is built from it and kept.
    private(set) static var stamp = 0

    /// The stored config with what is due laid over it. Decoded once, until it changes or a scheduled change comes due.
    private static func load() -> (json: String, file: File?)? {
        guard let raw = UserDefaults.standard.string(forKey: key) else { return nil }
        let now = Date().timeIntervalSince1970 * 1000
        if let c = cache, c.raw == raw, now < c.next { return (c.json, c.file) }
        let m = merged(raw, now: now)
        let file = try? JSONDecoder().decode(File.self, from: Data(m.json.utf8))
        cache = (raw, m.next, m.json, file)
        stamp += 1
        return (m.json, file)
    }

    static var current: File? { load()?.file }

    static func on(_ feature: String) -> Bool {
        let off = current?.off ?? []
        return !off.contains(feature) && !off.contains(feature + "@ios")
    }

    /// True when version `mine` is below `min`: numbers between dots, a missing one is 0.
    static func older(_ mine: String, than min: String) -> Bool {
        let a = mine.split(separator: ".").map { Int($0) ?? 0 }, b = min.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    /// Where to update from, when this version is older than the panel allows.
    static var newer: (needed: Bool, url: URL?) {
        guard let m = current?.min, let v = m.ios, !v.isEmpty, older(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "", than: v) else { return (false, nil) }
        return (true, m.iosUrl.flatMap { $0.hasPrefix("https://") ? URL(string: $0) : nil })
    }

    /// The day's narration: the pinned one while it lasts, else one a day in turn.
    static func hadithOfDay(_ all: [Hadith], now: Date = Date(), calendar: Calendar = .current) -> Hadith? {
        if let p = current?.hadithDay, p.until.map({ now.timeIntervalSince1970 * 1000 <= $0 }) ?? true,
           let h = all.first(where: { $0.title == p.title }) { return h }
        guard !all.isEmpty else { return nil }
        let day = Int((now.timeIntervalSince1970 + Double(calendar.timeZone.secondsFromGMT(for: now))) / 86400)
        return all[day % all.count]
    }

    static func tour(_ steps: [TourStep]) -> [TourStep] {
        guard let t = current?.tour else { return steps }
        return steps.map { s in
            let new = (t[s.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return new.isEmpty ? s : TourStep(id: s.id, text: new)
        }
    }

    /// The panel's `defaults` stand for a setting the reader has not chosen; his own choice wins.
    /// Anything unknown or out of range is left out. Call at start and when the config changes.
    static func registerDefaults() {
        words = (current?.words ?? [:]).filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        var d = defaults(load()?.json ?? "")
        // Until the reader chooses a size, theirs in the system counts.
        d[Pref.fontSize] = min(Pref.fontRange.upperBound, ((d[Pref.fontSize] as? Double ?? 27) * Font.grown).rounded())
        UserDefaults.standard.register(defaults: d)
    }

    static func defaults(_ json: String) -> [String: Any] {
        guard let d = (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])?["defaults"] as? [String: Any] else { return [:] }
        var out: [String: Any] = [:]
        // A JSON true is an NSNumber too, so a switch sent as the size is refused by its range.
        if let n = d["fontSize"] as? Double, Pref.fontRange.contains(n) { out[Pref.fontSize] = n }
        if let b = d["showTashkeel"] as? Bool { out[Pref.tashkeel] = b }
        if let s = d["appearance"] as? String, Look(rawValue: s) != nil { out[Look.key] = s }
        if let s = d["textFont"] as? String, ["amiri", "scheherazade"].contains(s) { out[Pref.textFont] = s }
        for (name, key) in [("joinLines", Pref.joined), ("strict", "strict"), ("useHints", "useHints")] {
            if let b = d[name] as? Bool { out[key] = b }
        }
        return out
    }

    /// The panel's message, while it lasts and unless the reader closed this one.
    static func notice(now: Date = Date()) -> Notice? {
        guard let n = current?.notice, !n.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if let u = n.until, now.timeIntervalSince1970 * 1000 > u { return nil }
        if let f = n.from, now.timeIntervalSince1970 * 1000 < f { return nil }
        if UserDefaults.standard.string(forKey: "noticeClosed") == n.text { return nil }
        return n
    }

    static func close(_ n: Notice) { UserDefaults.standard.set(n.text, forKey: "noticeClosed") }

    /// Fetches the config; true when it changed.
    @MainActor static func update() async -> Bool {
        guard let json = await Cloud.text("published/config", "json"),
              let new = try? JSONDecoder().decode(File.self, from: Data(json.utf8)) else { return false }
        if new.v == current?.v { return false }
        UserDefaults.standard.set(json, forKey: key)
        return true
    }
}

/// Shown while this version is older than the panel allows; it cannot be closed.
struct UpdateCard: View {
    let url: URL?
    @Environment(\.openURL) private var open
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.down.circle.fill").font(.ui(17)).foregroundColor(Theme.gold).padding(.top, 1)
                Text("يتوفر إصدار أحدث من التطبيق. حدّثه لتصلك الإصلاحات والمزايا الجديدة.").font(.ui(15)).foregroundColor(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
            if let url {
                Button { open(url) } label: {
                    Text("حدّث التطبيق").font(.ui(15, weight: .semibold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 44).background(RoundedRectangle(cornerRadius: 12).fill(Theme.teal))
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.tealBg))
        .padding(.horizontal, 20)
    }
}

/// The panel's message at the top of the home screen; it can be closed.
struct NoticeCard: View {
    let notice: Config.Notice
    let onClose: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "megaphone.fill").font(.ui(15)).foregroundColor(Theme.teal).padding(.top, 2)
            Text(notice.text).font(.ui(15)).foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onClose) {
                Image(systemName: "xmark").font(.ui(12, weight: .bold)).foregroundColor(Theme.sub)
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel("إغلاق الرسالة")
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.tealBg))
        .padding(.horizontal, 20)
    }
}

/// Labels given as a key (`Button("…")`, `Label("…", …)`, `.navigationTitle("…")`) are looked up in the bundle: here first.
private final class WordBundle: Bundle, @unchecked Sendable {
    override func localizedString(forKey key: String, value: String?, table: String?) -> String {
        Config.words[key] ?? super.localizedString(forKey: key, value: value, table: table)
    }
}

extension Text {
    /// Chosen over SwiftUI's own for every `Text("…")` and `Text(string)` in the app, so the panel's wording
    /// reaches them. What is not the app's own wording (a word of a du'a or an ayah, a narration, a deed) is
    /// drawn with `Text(verbatim:)` and never comes here.
    init(_ content: String) { self.init(verbatim: Config.words[content] ?? content) }
}
