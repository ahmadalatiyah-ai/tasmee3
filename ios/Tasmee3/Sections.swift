import Foundation

/// The home screen's sections and the sub-sections under each, from sections.json. A text's
/// `cat` places it; a category in no section gets a section of its own after them.
/// Must do what android Sections.kt does.
struct Sections: Decodable {
    struct Sub: Decodable, Hashable {
        let name: String
        let cats: [String]
        var grouped: Bool? = nil
    }
    struct Section: Decodable, Hashable {
        let name: String
        var today: String? = nil
        let subs: [Sub]
        /// Set from the control panel: not shown, nor its categories as sections of their own.
        var hidden: Bool? = nil
        var cats: [String] { subs.flatMap(\.cats) }
    }
    let sections: [Section]

    static let shipped: [Section] = {
        guard let url = Bundle.main.url(forResource: "sections", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(Sections.self, from: data) else { return [] }
        return file.sections
    }()

    /// The panel's sections (published/config), or those the app came with.
    static var current: [Section] { Config.current?.sections ?? shipped }

    /// The sections that have texts, with only their sub-sections that have texts, then a
    /// section for each other category, in the order the texts come.
    static func arrange(_ texts: [TextItem], from all: [Section] = current) -> [Section] {
        let have = Set(texts.map(\.cat))
        var out: [Section] = all.filter { $0.hidden != true }.compactMap { s in
            let subs = s.subs.filter { $0.cats.contains(where: have.contains) }
            return subs.isEmpty ? nil : Section(name: s.name, today: s.today, subs: subs)
        }
        let placed = Set(all.flatMap(\.cats))
        var seen = Set<String>()
        for t in texts where !placed.contains(t.cat) && seen.insert(t.cat).inserted {
            out.append(Section(name: t.cat, subs: [Sub(name: "", cats: [t.cat])]))
        }
        return out
    }
}

/// A heading or a text, as the home list shows them.
enum ListRow: Identifiable {
    case head(String, sub: Bool)
    case text(TextItem)
    var id: String {
        switch self {
        case .head(let h, let sub): return (sub ? "h2·" : "h1·") + h
        case .text(let t): return t.title
        }
    }
}

extension Sections {
    /// The rows of a section: under «الكل» (sub nil) each sub-section under its own heading,
    /// and a grouped sub-section under a heading for each group.
    static func rows(_ section: Section, sub: String?, texts: [TextItem]) -> [ListRow] {
        let subs = section.subs.filter { sub == nil || $0.name == sub }
        let headed = sub == nil && subs.count > 1
        var out: [ListRow] = []
        for s in subs {
            let mine = texts.filter { s.cats.contains($0.cat) }
            if mine.isEmpty { continue }
            if headed { out.append(.head(s.name, sub: false)) }
            if s.grouped == true {
                var order: [String] = [], by: [String: [TextItem]] = [:]
                for t in mine {
                    let g = t.group ?? ""
                    if by[g] == nil { order.append(g) }
                    by[g, default: []].append(t)
                }
                for g in order {
                    if !g.isEmpty { out.append(.head(g, sub: true)) }
                    out += by[g, default: []].map(ListRow.text)
                }
            } else {
                out += mine.map(ListRow.text)
            }
        }
        return out
    }
}

/// The «اليوم» card: the du'a of the day and of tonight, and the ziyara of the day, by weekday.
enum Today {
    /// Calendar weekday 1 is Sunday.
    static let days = ["الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"]

    /// The name of the day, and of the night that is coming (or that it still is, before dawn).
    static func names(_ date: Date = Date(), calendar: Calendar = .current) -> (day: String, night: String) {
        let w = calendar.component(.weekday, from: date) - 1
        let early = calendar.component(.hour, from: date) < 4
        return (days[w], days[early ? w : (w + 1) % 7])
    }

    private static func plain(_ s: String) -> String {
        AR.stripDiacritics(s).replacingOccurrences(of: "إ", with: "ا").replacingOccurrences(of: "أ", with: "ا")
    }

    /// The text of `cat` whose title names the day.
    static func find(_ day: String, in cat: String, _ texts: [TextItem]) -> TextItem? {
        let d = plain(day)
        return texts.first { $0.cat == cat && plain($0.title).hasSuffix(" " + d) }
    }

    /// What the card shows for a section: a label and a text each.
    static func items(_ kind: String, _ texts: [TextItem], date: Date = Date()) -> [(String, TextItem)] {
        let n = names(date)
        var out: [(String, TextItem)] = []
        if kind == "duas" || kind == "all" {
            if let t = find(n.day, in: "أدعية الأيام", texts) { out.append(("دعاء اليوم", t)) }
            if let t = find(n.night, in: "أدعية الليالي", texts) { out.append(("دعاء الليلة", t)) }
        }
        if kind == "ziyarat" || kind == "all" {
            if let t = find(n.day, in: "زيارات أيام الأسبوع", texts) { out.append(("زيارة اليوم", t)) }
        }
        return out
    }
}
