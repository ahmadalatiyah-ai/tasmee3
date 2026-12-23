import Foundation
import WidgetKit

/// Writes what the widgets show (`WidgetData`) and asks them to redraw.
enum WidgetFeed {
    private static let d = UserDefaults.standard

    /// Called by `Progress.save`: the day counts toward the days in a row, and the words gained are added.
    static func recited(gain: Int) {
        let today = WidgetData.dayNumber(Date())
        d.set(Streak.next(d.integer(forKey: "streak"), last: d.integer(forKey: "streakDay"), today: today), forKey: "streak")
        d.set(today, forKey: "streakDay")
        let days = (d.array(forKey: "recitedDays") as? [Int] ?? []).filter { $0 != today && $0 > today - 14 } + [today]
        d.set(days, forKey: "recitedDays")
        if gain > 0 { d.set(d.integer(forKey: "wordsRead") + gain, forKey: "wordsRead") }
    }

    /// Lines the reader has got through, from the texts recited: up to 24, a few from each.
    static func prompts(_ texts: [TextItem]) -> [WidgetData.Prompt] {
        var out: [WidgetData.Prompt] = []
        for t in texts.shuffled() where out.count < 24 {
            let reached = Progress.done(t.title) ? Int.max : Progress.pos(t.title)
            guard reached > 0, t.part == nil else { continue }
            var from = 0, mine: [WidgetData.Prompt] = []
            for line in t.lines {
                let ws = line.split(separator: " ").map(String.init), n = AR.wordCount(line, quran: t.shown != nil)
                from += n
                if from > reached { break }
                // Long enough to hold something back, short enough to fit.
                if (5...14).contains(ws.count) {
                    let k = max(2, ws.count * 2 / 5)
                    mine.append(.init(title: t.title, lead: ws.prefix(k).joined(separator: " "), rest: ws.count - k))
                }
            }
            out += mine.shuffled().prefix(4)
        }
        return out.shuffled()
    }

    static func refresh(_ texts: [TextItem], own: Set<String>, total: (String) -> Int) {
        guard !texts.isEmpty else { return }
        let cal = Calendar.current, noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
        // (Eight: the evening of the seventh shows the eighth's occasion.)
        let days: [WidgetData.Day] = (0..<8).map { k in
            // Today as it is now (before dawn the night is still the one before); the days after, at noon.
            let date = k == 0 ? Date() : cal.date(byAdding: .day, value: k, to: noon) ?? noon
            let h = Config.on("hadith") ? Config.hadithOfDay(Hadiths.all, now: date) : nil
            let day = cal.date(byAdding: .day, value: k, to: noon) ?? noon, hd = Amal.hijri(date), occ = Occasions.today(day)
            return .init(name: Today.days[cal.component(.weekday, from: date) - 1],
                         rows: Today.items("all", texts, date: date).prefix(3).map { .init(label: $0.0, title: $0.1.title) },
                         hadith: h.map { .init(label: $0.by, title: $0.text) },
                         hijri: "\(arNum(hd.d)) \(Amal.months[hd.m - 1])", occasion: occ.map { .init(title: $0.title, joy: $0.kind != "sorrow") }, maghrib: Sun.maghrib(day))
        }
        var last: WidgetData.Last?
        if let t = Progress.last, Progress.pos(t) > 0, !Progress.done(t), texts.contains(where: { $0.title == t }) {
            last = .init(title: t, pos: Progress.pos(t), total: max(Progress.pos(t), total(t)))
        }
        WidgetData(from: WidgetData.dayNumber(Date()), days: days, last: last, streak: d.integer(forKey: "streak"),
                   streakDay: d.integer(forKey: "streakDay"), words: d.integer(forKey: "wordsRead"),
                   prompts: prompts(texts.filter { !own.contains($0.title) }),   // (Not the reader's own: the Home Screen is seen by others.)
                   recited: d.array(forKey: "recitedDays") as? [Int]).save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
