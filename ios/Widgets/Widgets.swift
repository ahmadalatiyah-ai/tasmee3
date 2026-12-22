import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let data: WidgetData?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), data: WidgetData.load()) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(placeholder(in: context)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        // One entry now and one at the top of each hour for two days (the line to finish takes
        // turns by the hour, the day's card changes at midnight), and at each maghrib, when an
        // occasion begins and ends; then asked again.
        let data = WidgetData.load(), cal = Calendar.current
        let hour = cal.dateInterval(of: .hour, for: Date())?.start ?? Date()
        let later = (1..<48).compactMap { cal.date(byAdding: .hour, value: $0, to: hour) }
        let evenings = (data?.days ?? []).compactMap(\.maghrib).filter { $0 > Date() && $0 < later[later.count - 1] }
        completion(Timeline(entries: ([Date()] + later + evenings).sorted().map { Entry(date: $0, data: data) }, policy: .atEnd))
    }
}

private enum Look {
    /// The app's own text face (Amiri), bundled with the widgets.
    static func ar(_ size: CGFloat, bold: Bool = false) -> Font { .custom(bold ? "Amiri-Bold" : "Amiri-Regular", size: size) }
    static func pick(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { t in
            let v = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        })
    }
    static let bg = pick(0xFFFCF5, 0x151D20), ink = pick(0x1F2A28, 0xEDE9E0), sub = pick(0x6B7572, 0x9AA5A1)
    static let teal = pick(0x1A745E, 0x5FC2A6), gold = pick(0x8E6610, 0xE9C46A), card = pick(0x1F5A4B, 0x16352F)
    static let digits = Array("٠١٢٣٤٥٦٧٨٩")
    static func num(_ n: Int) -> String { String(String(n).map { $0.wholeNumberValue.map { digits[$0] } ?? $0 }) }
}

/// The week's recitals as seven dots, oldest first, today's ringed.
private struct WeekDots: View {
    let week: [Bool]
    var on = Look.teal, off = Look.sub.opacity(0.28)
    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(week.enumerated()), id: \.offset) { i, had in
                Circle().fill(had ? on : off).frame(width: 7, height: 7)
                    .overlay(Circle().stroke(on, lineWidth: i == 6 ? 1 : 0).padding(-2.5))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "سمّعت في \(Look.num(week.filter { $0 }.count)) من آخر سبعة أيام"))
    }
}

/// «اليوم»: the Hijri date as on a wall calendar, the day's occasion, its du'a and ziyara. Each size holds only what fits it
/// whole. Green, as the app's cards are; black from maghrib of the eve of a day of sorrow until its own maghrib.
struct TodayView: View {
    let entry: Entry
    let family: WidgetFamily

    private var day: WidgetData.Day? { entry.data?.day(entry.date) }
    private var occasion: WidgetData.Occasion? { entry.data?.occasion(entry.date) }
    private var sorrow: Bool { occasion?.joy == false }
    private var ink: Color { Color(red: 0.95, green: 0.94, blue: 0.91) }
    private var soft: Color { sorrow ? Color(white: 0.66) : Color(red: 0.72, green: 0.85, blue: 0.81) }
    private var accent: Color { sorrow ? Color(white: 0.86) : Color(red: 0.91, green: 0.77, blue: 0.42) }

    var body: some View {
        Group {
            if let day {
                switch family {
                case .accessoryInline: Text(verbatim: [day.hijri, day.rows.first?.title].compactMap { $0 }.joined(separator: " · "))
                case .systemSmall: small(day)
                case .systemMedium: medium(day)
                default: large(day)
                }
            } else {
                Text(verbatim: "افتح «تسميع» ليظهر هنا دعاء اليوم").font(.system(size: 14, weight: .semibold))
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .foregroundColor(ink)
        .ground(TodayGround(joy: occasion?.joy))
    }

    /// Amiri in a box of its own height: the face leaves much room above and below its letters.
    private func amiri(_ t: String, _ size: CGFloat, lines: Int = 1) -> some View {
        Text(verbatim: t).font(Look.ar(size, bold: true)).lineLimit(lines).minimumScaleFactor(0.5)
            .padding(.vertical, -size * 0.22)
    }

    private func label(_ t: String) -> some View {
        Text(verbatim: t).font(.system(size: 11, weight: .medium)).foregroundColor(soft).lineLimit(1)
    }

    /// «١٢ رجب», its number and its month apart.
    private func parts(_ day: WidgetData.Day) -> (String, String) {
        let p = (day.hijri ?? "").split(separator: " ", maxSplits: 1).map(String.init)
        return (p.first ?? "", p.count > 1 ? p[1] : "")
    }

    private func date(_ day: WidgetData.Day, _ big: CGFloat) -> some View {
        HStack(spacing: 9) {
            amiri(parts(day).0, big).foregroundColor(accent).fixedSize().padding(.vertical, -big * 0.14)
            VStack(alignment: .leading, spacing: 5) {
                amiri(parts(day).1, big * 0.4)
                label(day.name)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ r: WidgetData.Row, _ size: CGFloat, lines: Int = 1) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(r.label)
            amiri(r.title, size, lines: lines)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func title(_ o: WidgetData.Occasion, _ size: CGFloat, lines: Int) -> some View {
        Text(verbatim: o.title).font(.system(size: size, weight: .bold)).foregroundColor(accent)
            .lineLimit(lines).minimumScaleFactor(0.55).fixedSize(horizontal: false, vertical: true)
    }

    private var line: some View { Rectangle().fill(Color.white.opacity(0.16)) }

    private func small(_ day: WidgetData.Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            date(day, 44)
            Spacer(minLength: 6)
            if let o = occasion { title(o, 13, lines: 4) } else if let r = day.rows.first { row(r, 18, lines: 2) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL((day.rows.first?.title).map(WidgetData.link(text:)))
    }

    private func medium(_ day: WidgetData.Day) -> some View {
        HStack(spacing: 14) {
            VStack(spacing: 7) {
                label(day.name)
                amiri(parts(day).0, 54).foregroundColor(accent)
                amiri(parts(day).1, 18)
            }
            .frame(width: 78)
            .accessibilityElement(children: .combine)
            line.frame(width: 1)
            // Two rows, or one when the occasion's name leaves no room for both.
            ViewThatFits(in: .vertical) {
                side(day, 2)
                side(day, 1)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func side(_ day: WidgetData.Day, _ n: Int) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            if let o = occasion { title(o, 13, lines: 2) }
            rows(day, n, 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ day: WidgetData.Day, _ n: Int, _ size: CGFloat) -> some View {
        ForEach(Array(day.rows.prefix(n).enumerated()), id: \.offset) { _, r in
            Link(destination: WidgetData.link(text: r.title)) { row(r, size) }
        }
    }

    /// The narration whole or not at all: first with every row, then with fewer, then without it.
    private func large(_ day: WidgetData.Day) -> some View {
        ViewThatFits(in: .vertical) {
            full(day, 3, hadith: true)
            full(day, 2, hadith: true)
            full(day, 1, hadith: true)
            full(day, 3, hadith: false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func full(_ day: WidgetData.Day, _ n: Int, hadith: Bool) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 14) {
                date(day, 52).layoutPriority(1)
                if let o = occasion {
                    line.frame(width: 1, height: 52)
                    title(o, 13, lines: 4)
                }
            }
            line.frame(height: 1)
            Spacer(minLength: 0)
            rows(day, n, 19)
            Spacer(minLength: 0)
            if hadith, let h = day.hadith {
                line.frame(height: 1)
                Link(destination: WidgetData.hadithLink) {
                    VStack(alignment: .leading, spacing: 3) {
                        label("رواية اليوم · " + h.label)
                        Text(verbatim: h.title).font(Look.ar(16)).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.vertical, -6)
    }
}

/// The ground of «اليوم»: the app's green with its faint stars; brighter, with fireworks, on a day of joy; black on one of sorrow.
struct TodayGround: View {
    /// nil on a day with no occasion.
    let joy: Bool?

    /// Where each burst stands (parts of the width and the height) and its size: clear of the words, which each shape has elsewhere.
    static func bursts(_ size: CGSize) -> [(x: CGFloat, y: CGFloat, r: CGFloat)] {
        // (The smaller phones: fewer of them, the words taking more of the room.)
        if size.width > size.height * 1.5 { return size.width < 325 ? [(0.12, 0.66, 0.86), (0.05, 0.34, 0.36)] : [(0.15, 0.62, 1.0), (0.31, 0.44, 0.5), (0.06, 0.36, 0.42), (0.30, 0.82, 0.38)] }
        if size.width < 230 { return size.width < 150 ? [(0.14, 0.52, 0.46), (0.42, 0.53, 0.3), (0.68, 0.53, 0.38)] : [(0.17, 0.52, 0.66), (0.47, 0.50, 0.46), (0.76, 0.53, 0.54)] }
        if size.width < 325 { return [(0.18, 0.41, 0.62), (0.42, 0.34, 0.36), (0.44, 0.52, 0.42)] }
        return [(0.19, 0.42, 0.74), (0.43, 0.56, 0.5), (0.12, 0.70, 0.5), (0.47, 0.31, 0.36)]
    }
    private static let sparks = [Color(red: 0.96, green: 0.80, blue: 0.42), Color(red: 0.98, green: 0.93, blue: 0.80), Color(red: 0.55, green: 0.90, blue: 0.76), Color(red: 0.97, green: 0.66, blue: 0.52)]

    private var colors: [Color] {
        switch joy {
        case nil: return [Color(red: 0.14, green: 0.42, blue: 0.35), Color(red: 0.08, green: 0.27, blue: 0.23)]
        case true?: return [Color(red: 0.10, green: 0.50, blue: 0.40), Color(red: 0.04, green: 0.24, blue: 0.24)]
        case false?: return [Color(white: 0.11), Color(white: 0.04)]
        }
    }

    var body: some View {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Canvas { g, size in
                let s: CGFloat = 46
                for r in 0...Int(size.height / s) + 1 {
                    for c in 0...Int(size.width / s) + 1 {
                        // Two squares, one turned: the eight-pointed star.
                        let at = CGPoint(x: CGFloat(c) * s, y: CGFloat(r) * s), box = CGRect(x: -s * 0.35, y: -s * 0.35, width: s * 0.7, height: s * 0.7)
                        for turn in [0, Double.pi / 4] {
                            g.stroke(Path(box).applying(CGAffineTransform(rotationAngle: turn).concatenating(.init(translationX: at.x, y: at.y))), with: .color(.white.opacity(0.05)), lineWidth: 1)
                        }
                    }
                }
                if joy == true { fireworks(g, size) }
            })
            .accessibilityHidden(true)
    }

    private func fireworks(_ g: GraphicsContext, _ size: CGSize) {
        let unit = min(size.width, size.height) * 0.26
        for (b, c) in zip(Self.bursts(size), Self.sparks) {
            let at = CGPoint(x: size.width * b.x, y: size.height * b.y), r = unit * b.r
            g.fill(Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r)),
                   with: .radialGradient(Gradient(colors: [c.opacity(0.22), .clear]), center: at, startRadius: 0, endRadius: r))
            for k in 0..<16 {
                // Long rays and short ones in turn, each ending in a spark.
                let a = CGFloat(k) * .pi / 8, far = r * (k % 2 == 0 ? 1 : 0.68), dir = CGPoint(x: cos(a), y: sin(a))
                var ray = Path(); ray.move(to: CGPoint(x: at.x + dir.x * r * 0.26, y: at.y + dir.y * r * 0.26))
                ray.addLine(to: CGPoint(x: at.x + dir.x * far * 0.84, y: at.y + dir.y * far * 0.84))
                g.stroke(ray, with: .color(c.opacity(0.55)), style: StrokeStyle(lineWidth: max(1, r * 0.035), lineCap: .round))
                let d = max(1.2, r * 0.045)
                g.fill(Path(ellipseIn: CGRect(x: at.x + dir.x * far - d, y: at.y + dir.y * far - d, width: 2 * d, height: 2 * d)), with: .color(c.opacity(0.95)))
            }
        }
    }
}

/// «أكمِل من حفظك»: the opening of a line the reader has recited, the rest held back as blanks.
/// A new line each hour; a tap opens its text.
struct RecallView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        let lock = family == .accessoryRectangular
        Group {
            if let p = entry.data?.prompt(entry.date) {
                VStack(alignment: .leading, spacing: lock ? 1 : 6) {
                    Text(verbatim: "أكمِل من حفظك").font(Look.ar(lock ? 11 : 11.5, bold: true))
                        .foregroundColor(lock ? .primary : Color(red: 0.91, green: 0.77, blue: 0.42))
                    // The blanks, a dash for each word held back (at most six drawn).
                    Text(verbatim: p.lead + " " + Array(repeating: "ـــ", count: min(p.rest, 6)).joined(separator: " "))
                        .font(Look.ar(lock ? 13 : family == .systemSmall ? 17 : 20, bold: true))
                        .lineSpacing(lock ? 0 : 5).lineLimit(lock ? 2 : 4).minimumScaleFactor(0.7)
                        .accessibilityLabel(Text(verbatim: p.lead + "، ثم \(Look.num(p.rest)) كلمات تكملها من حفظك"))
                    if !lock {
                        Spacer(minLength: 0)
                        Text(verbatim: p.title).font(Look.ar(11.5)).foregroundColor(.white.opacity(0.7)).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .widgetURL(WidgetData.link(text: p.title))
            } else {
                Text(verbatim: "سمّع نصاً في «تسميع» فيسألك هنا عن سطر منه كل ساعة").font(Look.ar(lock ? 12 : 14))
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .foregroundColor(lock ? .primary : .white)
        .ground(lock ? .clear : Look.card)
    }
}

/// Days in a row: the number in a ring of the week's recitals (Lock Screen), or large with the week's dots.
struct StreakView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        let d = entry.data, s = d?.streak(on: entry.date) ?? 0, week = d?.week(entry.date) ?? Array(repeating: false, count: 7)
        let today = week.last == true
        Group {
            if family == .accessoryCircular {
                Gauge(value: Double(week.filter { $0 }.count), in: 0...7) { Text(verbatim: "أيام") } currentValueLabel: { Text(verbatim: Look.num(s)) }
                    .gaugeStyle(.accessoryCircularCapacity)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "أيام متتالية").font(Look.ar(12, bold: true)).foregroundColor(Look.gold)
                    Text(verbatim: Look.num(s)).font(Look.ar(46, bold: true)).foregroundColor(today ? Look.teal : Look.ink)
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text(verbatim: today ? "سمّعت اليوم" : s > 0 ? "سمّع اليوم لتحفظ تتابعك" : "ابدأ اليوم").font(Look.ar(12)).foregroundColor(Look.sub)
                    Spacer(minLength: 0)
                    WeekDots(week: week)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .foregroundColor(family == .accessoryCircular ? .primary : Look.ink)
        .ground(family == .accessoryCircular ? .clear : Look.bg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(Look.num(s)) أيام متتالية" + (today ? "، سمّعت اليوم" : "")))
    }
}

private extension View {
    /// iOS 17 wants the ground named as the container's; before it, the view paints its own.
    @ViewBuilder func ground(_ c: Color) -> some View {
        // (A Lock Screen widget has no room to give away, and no ground of its own.)
        if #unavailable(iOSApplicationExtension 17.0), c == .clear { self } else { ground(Rectangle().fill(c)) }
    }

    @ViewBuilder func ground<G: View>(_ g: G) -> some View {
        if #available(iOSApplicationExtension 17.0, *) { containerBackground(for: .widget) { g } } else { padding(14).background(g) }
    }
}

private struct TodaySized: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry
    var body: some View { TodayView(entry: entry, family: family) }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Provider()) { TodaySized(entry: $0) }
            .configurationDisplayName(Text(verbatim: "اليوم"))
            .description(Text(verbatim: "التاريخ الهجري ومناسبة اليوم، ودعاؤه وزيارته."))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryInline])
    }
}

struct RecallWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "recall", provider: Provider()) { RecallView(entry: $0) }
            .configurationDisplayName(Text(verbatim: "أكمِل من حفظك"))
            .description(Text(verbatim: "بداية سطر مما سمّعته، تكمله من حفظك. يتغيّر كل ساعة."))
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "streak", provider: Provider()) { StreakView(entry: $0) }
            .configurationDisplayName(Text(verbatim: "أيام متتالية"))
            .description(Text(verbatim: "كم يوماً متتالياً سمّعت، وأيام أسبوعك."))
            .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

@main
struct TasmeeWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        RecallWidget()
        StreakWidget()
    }
}
