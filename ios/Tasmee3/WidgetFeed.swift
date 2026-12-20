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
        if gain > 0 { d.set(d.integer(forKey: "wordsRead") + gain, forKey: "wordsRead") }
    }

    static func refresh(_ texts: [TextItem], total: (String) -> Int) {
        guard !texts.isEmpty else { return }
        let cal = Calendar.current, noon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
        let days: [WidgetData.Day] = (0..<7).map { k in
            // Today as it is now (before dawn the night is still the one before); the days after, at noon.
            let date = k == 0 ? Date() : cal.date(byAdding: .day, value: k, to: noon) ?? noon
            let h = Config.on("hadith") ? Config.hadithOfDay(Hadiths.all, now: date) : nil
            return .init(name: Today.days[cal.component(.weekday, from: date) - 1],
                         rows: Today.items("all", texts, date: date).prefix(3).map { .init(label: $0.0, title: $0.1.title) },
                         hadith: h.map { .init(label: $0.by, title: $0.text) })
        }
        var last: WidgetData.Last?
        if let t = Progress.last, Progress.pos(t) > 0, !Progress.done(t), texts.contains(where: { $0.title == t }) {
            last = .init(title: t, pos: Progress.pos(t), total: max(Progress.pos(t), total(t)))
        }
        WidgetData(from: WidgetData.dayNumber(Date()), days: days, last: last, streak: d.integer(forKey: "streak"),
                   streakDay: d.integer(forKey: "streakDay"), words: d.integer(forKey: "wordsRead")).save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
