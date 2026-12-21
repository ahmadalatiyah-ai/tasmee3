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
    /// Title → [cat, group]: a text of the published list (which has no groups) moved under a Ma'sum or a shrine.
    var place: [String: [String]]? = nil

    private static let file: Sections? = Bundle.main.url(forResource: "sections", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Sections.self, from: $0) }
    static let shipped: [Section] = file?.sections ?? []

    /// The texts with `place` applied; a moved text goes first in its group.
    static func place(_ texts: [TextItem]) -> [TextItem] {
        let map = file?.place ?? [:]
        var out: [TextItem] = [], moved: [TextItem] = []
        for t in texts {
            if let p = map[t.title], p.count == 2 {
                var m = TextItem(cat: p[0], title: t.title, lines: t.lines, marks: t.marks, heads: t.heads, part: t.part,
                                 shown: t.shown, shownAlt: t.shownAlt, notes: t.notes)
                m.group = p[1]
                moved.append(m)
            } else { out.append(t) }
        }
        for m in moved {
            if let i = out.firstIndex(where: { $0.cat == m.cat && $0.group == m.group }) {
                // After the moved ones already put first in that group.
                var j = i
                while j > 0, out[j - 1].cat == m.cat, out[j - 1].group == m.group { j -= 1 }
                var k = j
                while k < out.count, out[k].cat == m.cat, out[k].group == m.group, moved.contains(where: { $0.title == out[k].title }) { k += 1 }
                out.insert(m, at: k)
            } else if let i = out.lastIndex(where: { $0.cat == m.cat }) {
                out.insert(m, at: i + 1)
            } else { out.append(m) }
        }
        return out
    }

    /// The panel's sections (published/config), or those the app came with.
    static var current: [Section] { Config.current?.sections.map { merged($0, with: shipped) } ?? shipped }

    /// The panel's sections, with what this build has that the panel's list doesn't know yet:
    /// a new sub-section goes under the section of its name, a new section after the others.
    static func merged(_ panel: [Section], with shipped: [Section]) -> [Section] {
        let known = Set(panel.flatMap(\.cats))
        var out = panel
        for s in shipped {
            let fresh = s.subs.filter { !$0.cats.contains(where: known.contains) }
            if fresh.isEmpty { continue }
            if let i = out.firstIndex(where: { $0.name == s.name }) {
                out[i] = Section(name: out[i].name, today: out[i].today, subs: out[i].subs + fresh, hidden: out[i].hidden)
            } else {
                out.append(Section(name: s.name, today: s.today, subs: fresh))
            }
        }
        return out
    }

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
    /// The name of a Ma'sum, or a city, over the texts of a grouped sub-section.
    case group(String)
    case text(TextItem)
    var id: String {
        switch self {
        case .head(let h, let sub): return (sub ? "h2·" : "h1·") + h
        case .group(let g): return "g·" + g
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
                    if !g.isEmpty { out.append(.group(g)) }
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
        let edit = Config.current?.today, hide = Set(edit?.hide ?? [])
        if kind == "duas" || kind == "all" {
            if !hide.contains("dua"), let t = find(n.day, in: "أدعية الأيام", texts) { out.append(("دعاء اليوم", t)) }
            if !hide.contains("night"), let t = find(n.night, in: "أدعية الليالي", texts) { out.append(("دعاء الليلة", t)) }
        }
        if kind == "ziyarat" || kind == "all" {
            if !hide.contains("ziyara"), let t = find(n.day, in: "زيارات أيام الأسبوع", texts) { out.append(("زيارة اليوم", t)) }
        }
        // The panel's own rows, on their weekday or Hijri date.
        if kind == "all", let extra = edit?.extra, !extra.isEmpty {
            let w = Calendar.current.component(.weekday, from: date), h = Amal.hijri(date)
            for r in extra where (r.weekday ?? w) == w && (r.m ?? h.m) == h.m && (r.d ?? h.d) == h.d {
                if let t = texts.first(where: { $0.title == r.title }) { out.append((r.label, t)) }
            }
        }
        return out
    }
}
