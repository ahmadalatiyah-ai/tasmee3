import SwiftUI
import CoreText

/// Colours and fonts from the design: a dark green-black ground, or warm paper in light.
enum Theme {
    static let bg = Color("bg", dark: 0x0E1416, light: 0xF6F1E6)
    static let card = Color("card", dark: 0x151D20, light: 0xFFFCF5)
    static let raised = Color(dark: 0x182124, light: 0xEBE4D4)
    static let sheet = Color(dark: 0x131B1E, light: 0xFBF7EE)
    static let line = Color(dark: 0x2A3638, light: 0xDAD0BC)
    static let hairline = Color(dark: 0x1C2629, light: 0xE6DECD)
    static let ink = Color("ink", dark: 0xEDE9E0, light: 0x1F2A28)
    static let sub = Color(dark: 0x8F9A98, light: 0x5E6863)
    static let soft = Color(dark: 0xB9C2C0, light: 0x43504C)
    static let faint = Color(dark: 0x616E6C, light: 0x858176)
    static let teal = Color("teal", dark: 0x5FC2A6, light: 0x1A745E)
    static let tealSoft = Color(dark: 0x9FD4C3, light: 0x1B6B57)
    static let tealBg = Color("tealBg", dark: 0x14302A, light: 0xD8ECE4)
    static let orange = Color(dark: 0xF2A65A, light: 0xA3540A)
    static let orangeBg = Color(dark: 0x3A2A17, light: 0xFBE8D0)
    static let red = Color(dark: 0xFF8A80, light: 0xB6372C)
    static let redBg = Color(dark: 0x3A1D1C, light: 0xFAE0DC)
    static let redLine = Color(dark: 0x5A2422, light: 0xE5B3AC)
    static let gold = Color("gold", dark: 0xE9C46A, light: 0x8E6610)
    static let optional = Color(dark: 0x6F7B79, light: 0x7C7E78)
    static let box = Color(dark: 0x1F2A2D, light: 0xE0D8C7)
    static let weakBg = Color(dark: 0x4A3F1C, light: 0xF2E0A4)
    static let weakInk = Color(dark: 0xF4D98B, light: 0x7D5E0A)
    static let noteBg = Color(dark: 0x231E14, light: 0xFAF0D7)
    static let noteInk = Color(dark: 0xB8A47A, light: 0x75602B)
    /// Behind the segment being read, and the word in it, while the whole text shows.
    static let band = Color(dark: 0x1B2528, light: 0xEAE3D2)
    static let bandWord = Color(dark: 0x2A5F52, light: 0xA9DCCB)
    // Green cards keep light writing in both looks.
    static let tealCard = Color("tealCard", dark: 0x16352F, light: 0x1F5A4B)
    static let tealButton = Color(dark: 0x1D463E, light: 0x1F5A4B)
    static let onTeal = Color(hex: 0xF3F0E8)
    static let onTealSoft = Color(hex: 0xB8D9CF)
    static let splash = Color(hex: 0x12302A)
    /// The widest the content gets on a wide screen.
    static let readableWidth: CGFloat = 660

    /// The du'a text's font, chosen in the settings (`Pref.textFont`): Amiri (the default) or
    /// Scheherazade New; both bundled in Fonts/ (SIL Open Font License).
    /// It grows with the system's text size, as the interface does (`Font.ui`); `fixed` for the words
    /// of a text, whose lines are laid out by the size given.
    static func text(_ size: CGFloat, bold: Bool = false, fixed: Bool = false) -> Font {
        let size = fixed ? size : size * Font.grown
        if UserDefaults.standard.string(forKey: Pref.textFont) == "scheherazade" {
            return .custom(bold ? "ScheherazadeNew-Bold" : "ScheherazadeNew-Regular", fixedSize: size)
        }
        return .custom(bold ? "Amiri-Bold" : "Amiri-Regular", fixedSize: size)
    }

    /// The Qur'an, in the font chosen in the settings (`Pref.quranFont`): DigitalKhatt New Madina,
    /// made to match the printed Madinah mushaf (SIL Open Font License; the default), the King Fahd
    /// Complex's Hafs font ("hafs"), or Amiri Quran ("amiri"; SIL Open Font License).
    static func quran(_ size: CGFloat, font: String) -> Font {
        switch font {
        case "amiri": return .custom("AmiriQuran-Regular", fixedSize: size)
        case "hafs": return .custom("KFGQPCHAFSUthmanicScript-Regula", fixedSize: size)
        default: return .custom("DigitalKhattNewMadina-Regular", fixedSize: size)
        }
    }

    static func registerFonts() {
        for name in ["Amiri-Regular", "Amiri-Bold", "AmiriQuran-Regular", "KFGQPC-Hafs-V30", "DigitalKhattNewMadina-VF", "ScheherazadeNew-Regular", "ScheherazadeNew-Bold"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}

extension Font {
    /// How much larger the system's text size makes the interface: up to a third, so that the bars hold.
    static var grown: CGFloat { min(1.35, max(1, UIFontMetrics.default.scaledValue(for: 100) / 100)) }

    static func ui(_ size: CGFloat, weight: Weight = .regular) -> Font { .system(size: size * grown, weight: weight) }
}

extension View {
    /// On a wide screen (an open folding phone, an iPad) the content keeps a comfortable
    /// reading width in the middle, while the screen's ground still fills it all.
    func readable() -> some View {
        frame(maxWidth: Theme.readableWidth).frame(maxWidth: .infinity)
    }
}

extension Color {
    /// A theme colour the panel may have changed (`colors`), else the app's own.
    init(_ name: String, dark: UInt32, light: UInt32) {
        func hex(_ s: String?) -> UInt32? { s.flatMap { $0.hasPrefix("#") && $0.count == 7 ? UInt32($0.dropFirst(), radix: 16) : nil } }
        let c = Config.current?.colors?[name]
        self.init(dark: hex(c?.dark) ?? dark, light: hex(c?.light) ?? light)
    }

    init(dark: UInt32, light: UInt32) {
        self.init(UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .light ? light : dark)) })
    }

    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Arabic-Indic digits for numbers shown in the interface.
func arNum(_ n: Int) -> String {
    let d = Array("٠١٢٣٤٥٦٧٨٩")
    return String(String(n).map { $0.isASCII && $0.isNumber ? d[Int(String($0))!] : $0 })
}

/// Where each text was left, kept between launches.
enum Progress {
    private static let d = UserDefaults.standard

    static func pos(_ title: String) -> Int { d.integer(forKey: "pos." + title) }
    static func done(_ title: String) -> Bool { d.bool(forKey: "done." + title) }
    static var last: String? { d.string(forKey: "lastTitle") }

    static func save(_ title: String, pos: Int, total: Int) {
        if pos > d.integer(forKey: "pos." + title) { WidgetFeed.recited(gain: pos - d.integer(forKey: "pos." + title)) }
        d.set(pos, forKey: "pos." + title)
        d.set("" + title, forKey: "lastTitle")
        if total > 0 && pos >= total { d.set(true, forKey: "done." + title) }
    }

    /// Recited to the end by heart: how a narration becomes known.
    static func markDone(_ title: String) { d.set(true, forKey: "done." + title) }

    static func clear(_ title: String) {
        d.removeObject(forKey: "pos." + title)
        d.removeObject(forKey: "done." + title)
    }

    /// Words (index in the whole text) the reader struggled with last time.
    static func weak(_ title: String) -> Set<Int> {
        Set((d.array(forKey: "weak." + title) as? [Int]) ?? [])
    }

    /// After a reading: words that were hard join the set, words read cleanly leave it.
    static func updateWeak(_ title: String, hard: [Int], clean: [Int]) {
        var w = weak(title)
        w.subtract(clean)
        w.formUnion(hard)
        d.set(Array(w).sorted(), forKey: "weak." + title)
    }

    /// Saves which of the words just read were hard. `stuck`: also the word at the cursor,
    /// when the reader gave up there.
    /// `covered`: the text was hidden, so a word read right was read from memory.
    static func recordWeak(_ s: Session, stuck: Bool = false, covered: Bool = false) {
        let weak = Set(s.weakIDs)
        var hard: [Int] = [], clean: [Int] = []
        for w in s.words.prefix(s.pos) where !w.opt && !w.prior {
            if weak.contains(w.id) { hard.append(w.gid) } else if w.state == .shown { clean.append(w.gid) }
        }
        if stuck, s.pos < s.words.count { hard.append(s.words[s.pos].gid) }
        if !hard.isEmpty || !clean.isEmpty {
            updateWeak(s.title, hard: hard, clean: clean)
            let h = tally(Progress.hard(s.title), hard: hard, clean: clean, covered: covered, counted: &s.counted, today: today())
            d.set(h, forKey: "hard." + s.title)
        }
    }

    /// Per word (its index, as text): [recitals it was got wrong in, days it was read right
    /// since, the last such day]. Kept apart from `weak`, which one right reading clears.
    static func hard(_ title: String) -> [String: [Int]] {
        (d.dictionary(forKey: "hard." + title) as? [String: [Int]]) ?? [:]
    }

    static let chronicAfter = 3, cleanDays = 3

    /// Words got wrong in three recitals: they stay marked until read right on three days.
    static func chronic(_ h: [String: [Int]]) -> Set<Int> {
        Set(h.filter { $0.value.count == 3 && $0.value[0] >= chronicAfter }.compactMap { Int($0.key) })
    }
    static func chronic(_ title: String) -> Set<Int> { chronic(hard(title)) }

    /// «امسح أخطائي في هذا النص».
    static func forget(_ title: String) {
        d.removeObject(forKey: "weak." + title)
        d.set([String: [Int]](), forKey: "hard." + title)
    }

    static func today() -> Int {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return (c.year ?? 0) * 10000 + (c.month ?? 0) * 100 + (c.day ?? 0)
    }

    /// One recital's words added to the count. `counted` is the recital's own note of the words
    /// it has counted as wrong, with what they had before: saving twice counts once, and a word
    /// then forgiven («قرأتها صحيحة») goes back to what it had.
    static func tally(_ before: [String: [Int]], hard: [Int], clean: [Int], covered: Bool,
                      counted: inout [Int: [Int]], today: Int) -> [String: [Int]] {
        var h = before.filter { $0.value.count == 3 }
        for g in hard where counted[g] == nil {
            let e = h[String(g)] ?? [0, 0, 0]
            counted[g] = e
            h[String(g)] = [e[0] + 1, 0, 0]
        }
        for g in clean {
            if let e = counted.removeValue(forKey: g) { h[String(g)] = e[0] == 0 ? nil : e }
            guard covered, var e = h[String(g)], e[2] != today else { continue }
            e[1] += 1; e[2] = today
            h[String(g)] = e[1] >= cleanDays ? nil : e
        }
        return h
    }

#if DEBUG
    /// The rule, checked each time a debug build starts.
    static func tallyCheck() {
        var c: [Int: [Int]] = [:], h: [String: [Int]] = [:]
        for _ in 1...3 { c = [:]; h = tally(h, hard: [7], clean: [], covered: true, counted: &c, today: 1) }
        assert(chronic(h) == [7])
        // Saved twice in one recital: counted once. Then forgiven: back to what it had, and read right.
        c = [:]
        var g = tally(h, hard: [7], clean: [], covered: true, counted: &c, today: 2)
        g = tally(g, hard: [7], clean: [], covered: true, counted: &c, today: 2)
        assert(g["7"] == [4, 0, 0])
        g = tally(g, hard: [], clean: [7], covered: true, counted: &c, today: 2)
        assert(g["7"] == [3, 1, 2])
        // Right twice on one day is one day; the text open counts for nothing; the third day clears it.
        c = [:]
        g = tally(g, hard: [], clean: [7], covered: true, counted: &c, today: 2)
        g = tally(g, hard: [], clean: [7], covered: false, counted: &c, today: 3)
        assert(g["7"] == [3, 1, 2])
        g = tally(g, hard: [], clean: [7], covered: true, counted: &c, today: 3)
        g = tally(g, hard: [], clean: [7], covered: true, counted: &c, today: 4)
        assert(g["7"] == nil)
    }
#endif

    static var highlightWeak: Bool {
        get { d.object(forKey: "highlightWeak") as? Bool ?? true }
        set { d.set(newValue, forKey: "highlightWeak") }
    }
}

/// Texts the reader marked to find quickly, in the order they were marked.
enum Favourites {
    static var all: [String] {
        get { UserDefaults.standard.stringArray(forKey: "favourites") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "favourites") }
    }

    static func toggle(_ title: String) {
        if all.contains(title) { all.removeAll { $0 == title } } else { all.append(title) }
    }
}

/// Titles corrected after people had progress saved under the old ones (renames.json).
enum Renames {
    private struct File: Codable { let titles: [String: String]; let cats: [String: String] }
    private static let file: File? = Bundle.main.url(forResource: "renames", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(File.self, from: $0) }

    static func cat(_ c: String) -> String { file?.cats[c] ?? c }

    static func migrate() {
        for (old, new) in file?.titles ?? [:] { carry(old, to: new) }
    }

    /// Progress saved under a title the text no longer has.
    static func carry(_ old: String, to new: String) {
        let d = UserDefaults.standard
        for k in ["pos.", "done.", "weak.", "hard.", "hafz2."] {
            guard let v = d.object(forKey: k + old) else { continue }
            if d.object(forKey: k + new) == nil { d.set(v, forKey: k + new) }
            d.removeObject(forKey: k + old)
        }
        if d.string(forKey: "lastTitle") == old { d.set(new, forKey: "lastTitle") }
        let favs = Favourites.all
        if let i = favs.firstIndex(of: old) {
            var f = favs
            if f.contains(new) { f.remove(at: i) } else { f[i] = new }
            Favourites.all = f
        }
    }
}
