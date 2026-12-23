import Foundation

/// What the Home Screen widgets show. The app writes it for a week ahead each time it is used,
/// and the widgets read it: they have no texts of their own.
struct WidgetData: Codable {
    struct Row: Codable { var label, title: String }
    /// `hadith`: who said it as the label, its text as the title.
    /// `hijri`: «١٢ رجب». `maghrib`: when the next day's occasion takes the place of this one's.
    struct Day: Codable { var name: String; var rows: [Row]; var hadith: Row?; var hijri: String?; var occasion: Occasion?; var maghrib: Date? }
    struct Occasion: Codable { var title: String; var joy: Bool }
    /// A line the reader has recited, to finish from memory: its opening words, and how many words are held back.
    struct Prompt: Codable { var title, lead: String; var rest: Int }
    struct Last: Codable { var title: String; var pos, total: Int }

    /// The local day (days since 1970) of `days[0]`.
    var from: Int
    var days: [Day]
    var last: Last?
    var streak = 0, streakDay = 0, words = 0
    var prompts: [Prompt]? = nil
    /// The days (as `dayNumber`) something was recited on, the last few.
    var recited: [Int]? = nil

    /// The prompt for an hour: they take turns through the day.
    func prompt(_ date: Date) -> Prompt? {
        guard let p = prompts, !p.isEmpty else { return nil }
        return p[Int(date.timeIntervalSince1970 / 3600) % p.count]
    }

    /// The week ending on `date`, oldest first: whether each day had a recital.
    func week(_ date: Date) -> [Bool] {
        let today = Self.dayNumber(date), kept = recited ?? [], had = Set(kept)
        // Days before the first one kept: the streak itself says which they were.
        let live = Streak.live(streak, last: streakDay, today: today)
                let first = kept.min() ?? Int.max
        return (0..<7).map { let d = today - 6 + $0; return had.contains(d) || (live > 0 && d > streakDay - streak && d <= streakDay && d < first) }
    }

    static let group = "group.com.ahmad.tasmee3"
    private static let key = "widget.json"

    static func dayNumber(_ date: Date, _ calendar: Calendar = .current) -> Int {
        Int(floor((date.timeIntervalSince1970 + Double(calendar.timeZone.secondsFromGMT(for: date))) / 86400))
    }

    func day(_ date: Date) -> Day? {
        let k = Self.dayNumber(date) - from
        return days.indices.contains(k) ? days[k] : nil
    }

    /// The occasion on at `date`: from maghrib of the eve to maghrib of its day.
    func occasion(_ date: Date) -> Occasion? {
        guard let d = day(date) else { return nil }
        guard let m = d.maghrib, date >= m else { return d.occasion }
        return day(date.addingTimeInterval(86400))?.occasion
    }

    /// Days in a row up to [date]; a day missed and it is none.
    func streak(on date: Date) -> Int { Streak.live(streak, last: streakDay, today: Self.dayNumber(date)) }

    static func load() -> WidgetData? {
        UserDefaults(suiteName: group)?.data(forKey: key).flatMap { try? JSONDecoder().decode(WidgetData.self, from: $0) }
    }

    func save() {
        guard let d = try? JSONEncoder().encode(self) else { return }
        UserDefaults(suiteName: Self.group)?.set(d, forKey: Self.key)
    }

    /// Opens the app at a text, or at the narrations.
    static func link(text title: String) -> URL {
        var c = URLComponents()
        c.scheme = "tasmee3"; c.host = "text"; c.queryItems = [URLQueryItem(name: "t", value: title)]
        return c.url ?? URL(string: "tasmee3://home")!
    }
    static let hadithLink = URL(string: "tasmee3://hadith")!
}

/// Days in a row with something recited.
enum Streak {
    /// The count after reciting on [today], given the count as it stood on [last].
    static func next(_ streak: Int, last: Int, today: Int) -> Int {
        today == last ? max(streak, 1) : today == last + 1 ? streak + 1 : 1
    }
    /// The count to show on [today]: it holds through the day after the last one recited on.
    static func live(_ streak: Int, last: Int, today: Int) -> Int { today - last <= 1 ? streak : 0 }
}
