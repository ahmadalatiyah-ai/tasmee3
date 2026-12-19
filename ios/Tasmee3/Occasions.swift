import SwiftUI
import UserNotifications

/// A day of the Hijri year the app marks (occasions.json, or the control panel's list in
/// published/config): `joy` and `sorrow` show a card on the home screen and send a notice from
/// maghrib of the day before; `amal` is a night of a'mal, reminded the afternoon before. As android Occasions.kt.
struct Occasion: Codable, Equatable {
    let m: Int, d: Int
    let kind: String
    let title: String
    var body: String? = nil
}

enum Occasions {
    static let shipped: [Occasion] = {
        struct File: Decodable { let items: [Occasion] }
        guard let url = Bundle.main.url(forResource: "occasions", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode(File.self, from: data))?.items ?? []
    }()

    static var all: [Occasion] { Config.current?.occasions ?? shipped }

    /// Shown on the home screen, and (for `sorrow`) the dark look that day: on unless turned off.
    static let themesKey = "occasionThemes"
    static var themes: Bool { UserDefaults.standard.object(forKey: themesKey) as? Bool ?? true }

    /// The occasion now on, if the reader wants them shown: from maghrib of the day before to
    /// maghrib of its day. The date the app shows still turns at midnight.
    static func today(_ now: Date = Date()) -> Occasion? {
        guard themes, Config.on("occasions") else { return nil }
        let h = Amal.hijri(now < Sun.maghrib(now) ? now : now.addingTimeInterval(86400))
        return all.first { $0.kind != "amal" && $0.m == h.m && $0.d == h.d }
    }

    /// A day of mourning is dark, whatever look was chosen; any other day is as chosen.
    static func applyLook() {
        if today()?.kind == "sorrow" { Look.dark.apply() } else { Look.saved.apply() }
    }
}

/// The notices the phone itself gives (no server): the occasions, the nights of a'mal, and a
/// daily reminder of the day's du'a. Planned again each time the app opens, for the days ahead.
enum Notices {
    static let onKey = "notifyOn", occasionsKey = "notifyOccasions", amalKey = "notifyAmal"
    static let dailyKey = "notifyDaily", dailyTimeKey = "notifyDailyTime", maxKey = "notifyMax"

    struct Prefs {
        var occasions = true, amal = true, daily = true
        /// Minutes after midnight.
        var dailyTime = 8 * 60
        var max = 2
        static var saved: Prefs {
            let d = UserDefaults.standard
            func on(_ k: String) -> Bool { d.object(forKey: k) as? Bool ?? true }
            return Prefs(occasions: on(occasionsKey), amal: on(amalKey), daily: on(dailyKey),
                         dailyTime: d.object(forKey: dailyTimeKey) as? Int ?? 8 * 60,
                         max: d.object(forKey: maxKey) as? Int ?? 2)
        }
    }

    struct Planned: Equatable { let at: Date; let title: String; let body: String }

    /// What to give over the coming days: each day the occasion first, then the night of a'mal,
    /// then the daily reminder, and no more than `max` of them.
    static func plan(from now: Date = Date(), days: Int = 40, all: [Occasion] = Occasions.all, prefs: Prefs = .saved,
                     calendar cal: Calendar = .current) -> [Planned] {
        var out: [Planned] = []
        let start = cal.startOfDay(for: now)
        for i in 0..<days {
            guard let day = cal.date(byAdding: .day, value: i, to: start),
                  let next = cal.date(byAdding: .day, value: 1, to: day) else { continue }
            // Noon, so the Hijri date is the day's whatever the hour.
            let n = Amal.hijri(next.addingTimeInterval(12 * 3600))
            func at(_ minutes: Int) -> Date { cal.date(byAdding: .minute, value: minutes, to: day) ?? day }
            var list: [Planned] = []
            if prefs.occasions {
                // An occasion begins at maghrib of the day before, as its card and look do.
                for o in all where o.kind != "amal" && o.m == n.m && o.d == n.d {
                    list.append(Planned(at: Sun.maghrib(day, calendar: cal), title: o.title, body: o.body ?? ""))
                }
            }
            if prefs.amal {
                for o in all where o.kind == "amal" && o.m == n.m && o.d == n.d {
                    list.append(Planned(at: at(16 * 60), title: "الليلة " + o.title, body: o.body ?? ""))
                }
            }
            if prefs.daily {
                let name = Today.days[cal.component(.weekday, from: day) - 1]
                list.append(Planned(at: at(prefs.dailyTime), title: "دعاء يوم \(name)", body: "اقرأه اليوم من حفظك، ولو مقطعاً منه."))
            }
            out += list.prefix(max(0, prefs.max)).filter { $0.at > now }
        }
        // iOS keeps 64 at most.
        return Array(out.sorted { $0.at < $1.at }.prefix(60))
    }

    /// Plans the notices again from what is set now; nothing if they are off or not allowed.
    static func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard UserDefaults.standard.bool(forKey: onKey) else { return }
        center.getNotificationSettings { s in
            guard s.authorizationStatus == .authorized || s.authorizationStatus == .provisional else { return }
            for (i, p) in plan().enumerated() {
                let c = UNMutableNotificationContent()
                c.title = p.title; c.body = p.body; c.sound = .default
                let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: p.at)
                center.add(UNNotificationRequest(identifier: "n\(i)", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
            }
        }
    }

    /// Asks the phone's leave (once; after a refusal it is given in the phone's settings) and turns them on.
    static func enable(_ done: @escaping (Bool) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, _ in
            DispatchQueue.main.async {
                UserDefaults.standard.set(ok, forKey: onKey)
                schedule()
                done(ok)
            }
        }
    }
}

/// The day's occasion at the top of the home screen: festive for a birth or a feast, sober for a martyrdom.
struct OccasionCard: View {
    let occasion: Occasion
    private var joy: Bool { occasion.kind != "sorrow" }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if joy {
                Image(systemName: "sparkles").font(.system(size: 20)).foregroundColor(Color(hex: 0xE9C46A)).padding(.top, 4)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(occasion.title).font(Theme.text(21, bold: true))
                    .foregroundColor(joy ? Color(hex: 0xF4D98B) : Color(hex: 0xEDE9E0))
                    .fixedSize(horizontal: false, vertical: true)
                if let b = occasion.body, !b.isEmpty {
                    Text(b).font(.system(size: 14.5)).foregroundColor(joy ? Theme.onTealSoft : Color(hex: 0xA9A9A4))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .background(joy ? AnyView(Theme.tealCard.overlay(Ornament())) : AnyView(Color(hex: 0x0B0B0C)))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(joy ? Color(hex: 0xE9C46A).opacity(0.55) : Color(hex: 0x3A3A3C), lineWidth: 1))
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
    }
}

/// Gold lights falling once over the screen, the first time the app is opened on a day of joy.
struct Celebration: View {
    let onDone: () -> Void
    @State private var fall = false
    private struct Light { let x: CGFloat, size: CGFloat, delay: Double, time: Double }
    private let lights: [Light] = (0..<34).map { _ in
        Light(x: .random(in: 0...1), size: .random(in: 5...11), delay: .random(in: 0...1.2), time: .random(in: 2.2...3.4))
    }

    var body: some View {
        GeometryReader { g in
            ForEach(lights.indices, id: \.self) { i in
                let l = lights[i]
                StarShape().fill(Color(hex: 0xE9C46A))
                    .frame(width: l.size, height: l.size)
                    .position(x: l.x * g.size.width, y: fall ? g.size.height * 0.85 : -20)
                    .opacity(fall ? 0 : 0.95)
                    .animation(.easeIn(duration: l.time).delay(l.delay), value: fall)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            fall = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.8, execute: onDone)
        }
    }
}
