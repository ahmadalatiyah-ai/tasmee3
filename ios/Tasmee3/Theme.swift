import SwiftUI
import CoreText

/// Colours and fonts from the design (dark ground, warm text, teal accent).
enum Theme {
    static let bg = Color(hex: 0x0E1416)
    static let card = Color(hex: 0x151D20)
    static let raised = Color(hex: 0x182124)
    static let line = Color(hex: 0x2A3638)
    static let ink = Color(hex: 0xEDE9E0)
    static let sub = Color(hex: 0x8F9A98)
    static let soft = Color(hex: 0xB9C2C0)
    static let teal = Color(hex: 0x5FC2A6)
    static let tealSoft = Color(hex: 0x9FD4C3)
    static let tealBg = Color(hex: 0x14302A)
    static let orange = Color(hex: 0xF2A65A)
    static let red = Color(hex: 0xFF8A80)
    static let optional = Color(hex: 0x6F7B79)
    static let box = Color(hex: 0x1F2A2D)

    /// Amiri for the du'a text; bundled in Fonts/ (SIL Open Font License).
    static func text(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Amiri-Bold" : "Amiri-Regular", size: size)
    }

    static func registerFonts() {
        for name in ["Amiri-Regular", "Amiri-Bold"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}

extension Color {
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
        d.set(pos, forKey: "pos." + title)
        d.set("" + title, forKey: "lastTitle")
        if total > 0 && pos >= total { d.set(true, forKey: "done." + title) }
    }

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
    static func recordWeak(_ s: Session, stuck: Bool = false) {
        let weak = Set(s.weakIDs)
        var hard: [Int] = [], clean: [Int] = []
        for w in s.words.prefix(s.pos) where !w.opt && !w.prior {
            if weak.contains(w.id) { hard.append(w.gid) } else if w.state == .shown { clean.append(w.gid) }
        }
        if stuck, s.pos < s.words.count { hard.append(s.words[s.pos].gid) }
        if !hard.isEmpty || !clean.isEmpty { updateWeak(s.title, hard: hard, clean: clean) }
    }

    static var highlightWeak: Bool {
        get { d.object(forKey: "highlightWeak") as? Bool ?? true }
        set { d.set(newValue, forKey: "highlightWeak") }
    }
}
