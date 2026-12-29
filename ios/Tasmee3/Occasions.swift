import AVFoundation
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
    /// A picture for its pop-up (https), from the panel.
    var art: String? = nil
}

enum Occasions {
    static let shipped: [Occasion] = {
        struct File: Decodable { let items: [Occasion] }
        guard let url = Bundle.main.url(forResource: "occasions", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode(File.self, from: data))?.items ?? []
    }()

    static var all: [Occasion] { Config.current?.occasions ?? shipped }

    /// The occasion now on, for every reader (only the panel can switch them off): from maghrib of the day before to
    /// maghrib of its day. The date the app shows still turns at midnight.
    static func today(_ now: Date = Date()) -> Occasion? {
        guard Config.on("occasions") else { return nil }
        #if DEBUG
        // `-occasion 8-3`: as if that day of the Hijri year were on.
        if let s = UserDefaults.standard.string(forKey: "occasion") { return all.first { $0.kind != "amal" && "\($0.m)-\($0.d)" == s } }
        #endif
        let h = Amal.hijri(now < Sun.maghrib(now) ? now : now.addingTimeInterval(86400))
        return all.first { $0.kind != "amal" && $0.m == h.m && $0.d == h.d }
    }

    /// The day's own film for its pop-up, if one was made and has come.
    static func film(_ o: Occasion) -> URL? {
        guard o.art == nil else { return nil }
        let f = Films.dir.appendingPathComponent(Films.name(o))
        return FileManager.default.fileExists(atPath: f.path) ? f : nil
    }

    /// A day of mourning is dark, whatever look was chosen; any other day is as chosen.
    static func applyLook() {
        if today()?.kind == "sorrow" { Look.dark.apply() } else { Look.saved.apply() }
    }
}

/// The films of the pop-ups (films/ in the repository) are not in the app: each comes in the week before its day, and
/// goes after it. A day without a film, or whose film did not come, has the card the app draws. As android OccasionFilms.
enum Films {
    private static let address = "https://tasmee3-films.ahmadalatiyah.workers.dev/"
    static let dir: URL = {
        var d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("films")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? d.setResourceValues(v)
        return d
    }()

    static func name(_ o: Occasion) -> String { "occasion-\(o.m)-\(o.d).mp4" }

    /// Those of today and the seven days after it.
    static func near(_ now: Date = Date()) -> [String] {
        let days = (0...7).map { Amal.hijri(now.addingTimeInterval(Double($0) * 86400)) }
        return Occasions.all.filter { o in o.kind != "amal" && o.art == nil && days.contains { $0.m == o.m && $0.d == o.d } }.map(name)
    }

    @MainActor private static var busy = false

    @MainActor static func fetch() async {
        guard !busy, Config.on("occasions") else { return }
        busy = true
        defer { busy = false }
        let near = Self.near(), fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where !near.contains(f) { try? fm.removeItem(at: dir.appendingPathComponent(f)) }
        for f in near {
            let file = dir.appendingPathComponent(f)
            guard !fm.fileExists(atPath: file.path), let url = URL(string: address + f) else { continue }
            var ask = URLRequest(url: url)
            ask.allowsConstrainedNetworkAccess = false
            // (No film for that day is a 404; a network's sign-in page is not a film.)
            guard let (tmp, r) = try? await URLSession.shared.download(for: ask), (r as? HTTPURLResponse)?.statusCode == 200, r.mimeType == "video/mp4" else { continue }
            try? fm.moveItem(at: tmp, to: file)
        }
    }
}

/// The notices the phone itself gives (no server): the occasions, the nights of a'mal, and a
/// daily reminder of the day's du'a. Planned again each time the app opens, for the days ahead.
enum Notices {
    static let onKey = "notifyOn", occasionsKey = "notifyOccasions", amalKey = "notifyAmal"
    static let dailyKey = "notifyDaily", dailyTimeKey = "notifyDailyTime", extraKey = "notifyExtra"

    struct Prefs {
        var occasions = true, amal = true, daily = true
        /// Minutes after midnight.
        var dailyTime = 8 * 60
        var extra = true
        static var saved: Prefs {
            let d = UserDefaults.standard
            func on(_ k: String) -> Bool { d.object(forKey: k) as? Bool ?? true }
            return Prefs(occasions: on(occasionsKey), amal: on(amalKey), daily: on(dailyKey),
                         dailyTime: d.object(forKey: dailyTimeKey) as? Int ?? 8 * 60,
                         extra: on(extraKey))
        }
    }

    struct Planned: Equatable { let at: Date; let title: String; let body: String; var open: String? = nil }

    /// What was opened today, so a reminder of it is not given: titles, and "cat:" for their kinds.
    static func opened(_ now: Date = Date()) -> Set<String> {
        let d = UserDefaults.standard
        guard d.string(forKey: "openedDay") == day(now) else { return [] }
        return Set(d.stringArray(forKey: "openedToday") ?? [])
    }

    static func markOpened(_ keys: [String], _ now: Date = Date()) {
        let all = opened(now).union(keys)
        UserDefaults.standard.set(day(now), forKey: "openedDay")
        UserDefaults.standard.set(Array(all), forKey: "openedToday")
    }

    private static func day(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// Whether what a reminder opens is already among `read`.
    static func done(_ open: String?, _ read: Set<String>) -> Bool {
        switch open {
        case "today.dua": return read.contains("cat:أدعية الأيام")
        case "today.ziyara": return read.contains("cat:زيارات أيام الأسبوع")
        case let t?: return read.contains(t)
        case nil: return false
        }
    }

    static func link(_ open: String) -> URL? {
        var c = URLComponents(); c.scheme = "tasmee3"
        switch open {
        case "amal", "hadith": c.host = open
        case "today.dua", "today.ziyara": c.host = "today"; c.queryItems = [URLQueryItem(name: "k", value: String(open.dropFirst(6)))]
        default: c.host = "open"; c.queryItems = [URLQueryItem(name: "t", value: open)]
        }
        return c.url
    }

    /// A night's notice comes this long after maghrib, so it follows the adhan.
    static let afterMaghrib: TimeInterval = 5 * 60

    /// What to give over the coming days: the occasion, the night of a'mal, the daily reminder,
    /// and the panel's own reminders.
    static func plan(from now: Date = Date(), days: Int = 40, all: [Occasion] = Occasions.all, prefs: Prefs = .saved,
                     calendar cal: Calendar = .current,
                     reminders: [Config.Reminder] = Config.current?.reminders ?? [], read: Set<String> = Notices.opened()) -> [Planned] {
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
                    list.append(Planned(at: Sun.maghrib(day, calendar: cal).addingTimeInterval(Self.afterMaghrib), title: o.title, body: o.body ?? ""))
                }
            }
            if prefs.amal {
                for o in all where o.kind == "amal" && o.m == n.m && o.d == n.d {
                    list.append(Planned(at: Sun.maghrib(day, calendar: cal).addingTimeInterval(Self.afterMaghrib), title: "الليلة " + o.title, body: o.body ?? ""))
                }
            }
            if prefs.daily {
                let name = Today.days[cal.component(.weekday, from: day) - 1]
                list.append(Planned(at: at(prefs.dailyTime), title: "دعاء يوم \(name)", body: "اقرأه اليوم من حفظك، ولو مقطعاً منه.", open: "today.dua"))
            }
            if prefs.extra {
                let w = cal.component(.weekday, from: day)
                for r in reminders where (r.days?.isEmpty ?? true) || (r.days?.contains(w) ?? false) {
                    if i == 0 && r.unread == true && done(r.open, read) { continue }
                    let when = r.after.map { Sun.maghrib(day, calendar: cal).addingTimeInterval(Double($0) * 60) } ?? at(r.time ?? 480)
                    list.append(Planned(at: when, title: r.title, body: r.body ?? "", open: r.open))
                }
            }
            out += list.filter { $0.at > now }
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
                if let o = p.open { c.userInfo = ["open": o] }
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

/// A tap on a notice opens what it is about.
final class NoticeTaps: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoticeTaps()
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        if let o = response.notification.request.content.userInfo["open"] as? String, let url = Notices.link(o) {
            // After the screen is up, when the app was started by the tap.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { UIApplication.shared.open(url) }
        }
        done()
    }
}

/// The day's occasion at the top of the home screen: festive for a birth or a feast, sober for a martyrdom.
struct OccasionCard: View {
    let occasion: Occasion
    private var joy: Bool { occasion.kind != "sorrow" }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if joy {
                Image(systemName: "sparkles").font(.ui(20)).foregroundColor(Color(hex: 0xE9C46A)).padding(.top, 4)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(occasion.title).font(Theme.text(21, bold: true))
                    .foregroundColor(joy ? Color(hex: 0xF4D98B) : Color(hex: 0xEDE9E0))
                    .fixedSize(horizontal: false, vertical: true)
                if let b = occasion.body, !b.isEmpty {
                    Text(b).font(.ui(14.5)).foregroundColor(joy ? Theme.onTealSoft : Color(hex: 0xA9A9A4))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .background(joy ? AnyView(Theme.tealCard.overlay(Ornament()).overlay(Glitter())) : AnyView(Color(hex: 0x0B0B0C)))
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

/// Shown once when the app is opened during an occasion: a card in the middle over the dimmed
/// app, with a motion piece and the words coming in, and ✕ under it. As android OccasionPop.
// shortcut: the motion is drawn here (a banner, the lights); real artwork per occasion comes later as a file.
struct OccasionPop: View {
    let occasion: Occasion
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var step = 0
    private var joy: Bool { occasion.kind != "sorrow" }

    var body: some View {
        if let film = Occasions.film(occasion) { FilmPop(film: film, label: [occasion.title, occasion.body ?? ""].joined(separator: ". "), onClose: onClose) }
        else { card }
    }

    private var card: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea().onTapGesture(perform: onClose)
            VStack(spacing: 18) {
                ZStack {
                    if let art = occasion.art, art.hasPrefix("https://"), let url = URL(string: art) {
                        Color.black
                        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped()
                        LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                    }
                    else if joy { Theme.tealCard.overlay(Ornament()); Celebration {} }
                    else {
                        LinearGradient(colors: [Color(hex: 0x1C1C1E), .black], startPoint: .top, endPoint: .bottom)
                        Banner(still: still).padding(.top, 34).padding(.horizontal, 30).frame(maxHeight: .infinity, alignment: .top)
                    }
                    VStack(spacing: 12) {
                        if joy { Image(systemName: "sparkles").font(.ui(44)).foregroundColor(Color(hex: 0xE9C46A)).accessibilityHidden(true) }
                        Text(occasion.title).font(Theme.text(27, bold: true))
                            .foregroundColor(joy ? Color(hex: 0xF4D98B) : Color(hex: 0xEDE9E0))
                            .opacity(step > 0 ? 1 : 0).offset(y: step > 0 ? 0 : 14)
                        if let b = occasion.body, !b.isEmpty {
                            Text(b).font(.ui(16)).foregroundColor(joy ? Theme.onTealSoft : Color(hex: 0xA9A9A4))
                                .opacity(step > 1 ? 1 : 0).offset(y: step > 1 ? 0 : 10)
                        }
                    }
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(24).frame(maxHeight: .infinity, alignment: joy ? .center : .bottom)
                }
                .frame(maxWidth: 340).aspectRatio(0.72, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 28))
                .overlay(RoundedRectangle(cornerRadius: 28).stroke(joy ? Color(hex: 0xE9C46A).opacity(0.55) : Color(hex: 0x3A3A3C), lineWidth: 1))
                .accessibilityElement(children: .combine)
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.ui(17, weight: .bold)).foregroundColor(.white)
                        .frame(width: 48, height: 48).background(Circle().fill(Color.white.opacity(0.22)))
                }
                .accessibilityLabel("إغلاق")
            }
            .padding(.horizontal, 34)
            .scaleEffect(step >= 0 && appeared ? 1 : 0.9).opacity(appeared ? 1 : 0)
        }
        .onAppear {
            if still { appeared = true; step = 2; return }
            withAnimation(.easeOut(duration: 0.35)) { appeared = true }
            withAnimation(.easeOut(duration: 0.6).delay(0.5)) { step = 1 }
            withAnimation(.easeOut(duration: 0.6).delay(1.0)) { step = 2 }
        }
    }
    @State private var appeared = false
}

/// The day's film in an arch in the middle of the app, played once and left on its last picture. As android FilmPop.
private struct FilmPop: View {
    let film: URL
    let label: String
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var player = AVPlayer()
    @State private var appeared = false

    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width * 0.81, g.size.height * 0.80 * Arch.ratio, 520)
            ZStack {
                Color.black.opacity(0.28).ignoresSafeArea().onTapGesture(perform: onClose)
                    .accessibilityHidden(true)
                FilmView(player: player)
                    .background(Color(hex: 0xD9D2C6))
                    .clipShape(Arch())
                    .overlay(Arch().stroke(Color(hex: 0xF0D9A0), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
                    .accessibilityElement().accessibilityLabel(label).accessibilityAddTraits(.isImage)
                    // On the arch's shoulder, outside the picture. (Left is given: the app reads right to left.)
                    .overlay(alignment: .top) {
                        Button(action: onClose) {
                            Image(systemName: "xmark").font(.ui(13, weight: .bold)).foregroundColor(Color(hex: 0x26211C))
                                .frame(width: 30, height: 30).background(Circle().fill(Color(hex: 0xEDE6D6)))
                                .frame(width: 48, height: 48).contentShape(Rectangle())
                        }
                        .accessibilityLabel("إغلاق")
                        .offset(x: -w * 0.44, y: w / Arch.ratio * 0.05 - 24)
                    }
                    .frame(width: w, height: w / Arch.ratio)
                    .scaleEffect(appeared ? 1 : 0.94).opacity(appeared ? 1 : 0)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .onAppear {
            player.isMuted = true
            player.replaceCurrentItem(with: AVPlayerItem(url: film))
            // Reduced motion: the last picture, with all its words (the films are 240 pictures, ten seconds).
            if still { player.seek(to: CMTime(value: 239, timescale: 24), toleranceBefore: .zero, toleranceAfter: .zero); appeared = true; return }
            withAnimation(.easeOut(duration: 0.5)) { appeared = true }
            player.play()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in if !still { player.play() } }
        .onDisappear { player.pause() }
    }
}

private struct FilmView: UIViewRepresentable {
    let player: AVPlayer
    final class Screen: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }
    func makeUIView(context: Context) -> Screen {
        let v = Screen()
        (v.layer as? AVPlayerLayer)?.player = player
        (v.layer as? AVPlayerLayer)?.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ v: Screen, context: Context) {}
}

/// The pointed arch of the films (876 × 1572): the same curve as their door.
private struct Arch: Shape {
    static let ratio: CGFloat = 876.0 / 1572
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x / 674 * r.width, y: r.minY + y / 1210 * r.height) }
        var a = Path()
        a.move(to: p(337, 0))
        a.addCurve(to: p(0, 394), control1: p(238, 58), control2: p(0, 150))
        a.addLine(to: p(0, 1168)); a.addQuadCurve(to: p(42, 1210), control: p(0, 1210))
        a.addLine(to: p(632, 1210)); a.addQuadCurve(to: p(674, 1168), control: p(674, 1210))
        a.addLine(to: p(674, 394)); a.addCurve(to: p(337, 0), control1: p(674, 150), control2: p(436, 58))
        a.closeSubpath()
        return a
    }
}

/// A black banner on its pole, waving: the wave runs along the cloth and grows away from the pole.
private struct Banner: View {
    let still: Bool
    var body: some View {
        TimelineView(.animation(paused: still)) { time in
            Canvas { g, size in
                let t = time.date.timeIntervalSinceReferenceDate * 2.4
                // The app reads right to left: the pole stands on the right and the cloth flies left.
                let pole = size.width - 6, w = size.width - 20, top = 8.0, h = min(size.height * 0.62, w * 0.62)
                func y(_ f: Double, _ base: Double) -> Double { base + sin(f * 7 - t) * 9 * f + sin(f * 3 - t * 0.7) * 5 * f }
                let n = 28
                var cloth = Path()
                cloth.move(to: CGPoint(x: pole, y: top))
                for i in 1...n { let f = Double(i) / Double(n); cloth.addLine(to: CGPoint(x: pole - w * f, y: y(f, top))) }
                for i in stride(from: n, through: 0, by: -1) { let f = Double(i) / Double(n); cloth.addLine(to: CGPoint(x: pole - w * f, y: y(f, top + h))) }
                cloth.closeSubpath()
                g.fill(cloth, with: .linearGradient(Gradient(colors: [Color(hex: 0x050505), Color(hex: 0x2A2A2D), Color(hex: 0x050505), Color(hex: 0x232326)]),
                                                    startPoint: CGPoint(x: pole - w * (0.5 + 0.5 * sin(t * 0.5)), y: 0), endPoint: CGPoint(x: pole - w, y: 0)))
                g.stroke(cloth, with: .color(Color(hex: 0x3A3A3C)), lineWidth: 0.8)
                g.fill(Path(roundedRect: CGRect(x: pole - 2, y: 0, width: 4, height: top + h + 26), cornerRadius: 2), with: .color(Color(hex: 0x8E8E93)))
            }
        }
        .aspectRatio(1.05, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Small gold stars twinkling over the card of a day of joy, for as long as the occasion lasts.
private struct Glitter: View {
    @Environment(\.accessibilityReduceMotion) private var still
    private struct Spark { let x: Double, y: Double, size: Double, period: Double, phase: Double }
    private let sparks: [Spark] = (0..<14).map { _ in
        Spark(x: .random(in: 0.03...0.97), y: .random(in: 0.08...0.92), size: .random(in: 4...9), period: .random(in: 1.6...3.2), phase: .random(in: 0...6.28))
    }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: still)) { time in
            Canvas { g, size in
                let t = time.date.timeIntervalSinceReferenceDate
                for s in sparks {
                    let a = still ? 0.5 : max(0, sin(t * 2 * .pi / s.period + s.phase))
                    let r = CGRect(x: s.x * size.width - s.size / 2, y: s.y * size.height - s.size / 2, width: s.size, height: s.size)
                    g.fill(StarShape().path(in: r), with: .color(Color(hex: 0xF4D98B).opacity(a * 0.85)))
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
