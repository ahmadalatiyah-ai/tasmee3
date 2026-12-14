import Foundation

// Learning narrations by heart: the forty the reader set out to learn, when each known one
// comes back, and the questions about them. The same rules as android/…/HadithPlan.kt.

/// When a known narration is to be recited again: after a day, then three, a week, a month.
struct Recall: Codable, Equatable {
    /// When it changed (ms), for the account: the newer one wins.
    var t: Int
    /// Which of the gaps it is in.
    var step: Int
    /// The day it comes back, counted as in `today`.
    var due: Int

    static let gaps = [1, 3, 7, 30]

    static var today: Int {
        let now = Date()
        return Int((now.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: now))) / 86_400)
    }

    /// After reciting it; nil: nothing changes, it was right but not yet due.
    static func after(_ r: Recall?, right: Bool, today: Int, now: Int) -> Recall? {
        if let r, right {
            guard r.due <= today else { return nil }
            let step = min(r.step + 1, gaps.count - 1)
            return Recall(t: now, step: step, due: today + gaps[step])
        }
        return Recall(t: now, step: 0, due: today + gaps[0])
    }
}

/// The narrations chosen to learn, in order.
struct HadithPlan: Codable, Equatable {
    static let size = 40
    var t: Int
    var titles: [String]
    /// 1 for the first forty. Those already known count in the first only.
    var round: Int

    /// Up to forty of `pool`: what is known first, then from each category in turn.
    static func pick(_ pool: [Hadith], round: Int, known: (String) -> Bool) -> [String] {
        let done = pool.filter { known($0.title) }, new = pool.filter { !known($0.title) }
        return Array(((round == 1 ? done : []) + inTurn(new)).prefix(size)).map(\.title)
    }

    private static func inTurn(_ list: [Hadith]) -> [Hadith] {
        var cats: [String] = []
        for h in list where !cats.contains(h.cat) { cats.append(h.cat) }
        let by = cats.map { c in list.filter { $0.cat == c } }
        return (0..<(by.map(\.count).max() ?? 0)).flatMap { i in by.compactMap { i < $0.count ? $0[i] : nil } }
    }
}

/// What the phone keeps of all this.
enum HadithStore {
    private static let d = UserDefaults.standard
    private static func read<T: Decodable>(_ k: String) -> T? { d.data(forKey: k).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private static func write<T: Encodable>(_ k: String, _ v: T?) {
        if let v { d.set(try? JSONEncoder().encode(v), forKey: k) } else { d.removeObject(forKey: k) }
    }

    static var now: Int { Int(Date().timeIntervalSince1970 * 1000) }

    static var plan: HadithPlan? {
        get { read("hadithPlan") }
        set { write("hadithPlan", newValue) }
    }
    static var recall: [String: Recall] {
        get { read("hadithRecall") ?? [:] }
        set { write("hadithRecall", newValue) }
    }

    static var known: [Hadith] { Hadiths.all.filter { Progress.done($0.title) } }

    /// Known ones whose day has come, the longest waiting first.
    static var due: [Hadith] {
        let r = recall, today = Recall.today
        func day(_ h: Hadith) -> Int { r[h.title]?.due ?? 0 }
        return known.filter { day($0) <= today }.sorted { day($0) < day($1) }
    }

    /// A narration was recited from memory.
    static func recited(_ title: String, right: Bool) {
        if let n = Recall.after(recall[title], right: right, today: Recall.today, now: now) { recall[title] = n }
    }
}

/// What a question about a narration asks for.
enum HadithAsk: Int, CaseIterable {
    /// Its opening is shown, and the reader goes on.
    case rest = 1
    /// Only its subject and who said it are shown.
    case whole = 2
    /// All of it is shown: who said it?
    case who = 4

    var name: String {
        switch self {
        case .rest: return "أكمل الرواية"
        case .whole: return "سمّعها من موضوعها"
        case .who: return "من القائل؟"
        }
    }
}

struct HadithQuestion {
    let hadith: Hadith
    let ask: HadithAsk
    /// For «من القائل؟».
    var names: [String] = []
}

enum HadithQuiz {
    /// One question about each of up to `count` of the known narrations, those that are still
    /// weak more often than the rest.
    static func make(_ known: [Hadith], all: [Hadith], count: Int, asks: Int) -> [QuizCard] {
        let recall = HadithStore.recall
        let kinds = HadithAsk.allCases.filter { asks & $0.rawValue != 0 }
        guard !kinds.isEmpty else { return [] }
        func weight(_ h: Hadith) -> Double {
            Double(4 - min(3, recall[h.title]?.step ?? 0)) + (Progress.weak(h.title).isEmpty ? 0 : 3)
        }
        let order = known.map { ($0, pow(Double.random(in: 0.0001..<1), 1 / weight($0))) }.sorted { $0.1 > $1.1 }.map(\.0)
        // The kinds in turn, so a short test has some of each.
        let first = Int.random(in: 0..<kinds.count)
        return order.prefix(count).enumerated().map { i, h in card(h, kinds[(first + i) % kinds.count], all: all) }
    }

    static func card(_ h: Hadith, _ ask: HadithAsk, all: [Hadith]) -> QuizCard {
        var q = HadithQuestion(hadith: h, ask: ask)
        if ask == .who {
            let others = Set(all.map(\.by)).subtracting([h.by]).shuffled().prefix(3)
            q.names = (others + [h.by]).shuffled()
        }
        return QuizCard(item: h.item, segs: 0...0, prompt: ask == .rest ? opening(h, all: all) : 0, hadith: q)
    }

    /// How many words to show: up to three, or as many as tell it apart from the others.
    static func opening(_ h: Hadith, all: [Hadith]) -> Int {
        func norms(_ x: Hadith) -> [String] { x.text.split(separator: " ").map { AR.norm(String($0)) }.filter { !$0.isEmpty } }
        let mine = norms(h), others = all.filter { $0.title != h.title }.map(norms)
        var n = max(1, min(3, mine.count / 3))
        while n < mine.count - 2, others.contains(where: { $0.starts(with: mine.prefix(n)) }) { n += 1 }
        return n
    }
}
