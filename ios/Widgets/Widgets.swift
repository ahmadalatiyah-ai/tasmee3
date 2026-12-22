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
        // turns by the hour, the day's card changes at midnight), then asked again.
        let data = WidgetData.load(), cal = Calendar.current
        let hour = cal.dateInterval(of: .hour, for: Date())?.start ?? Date()
        let later = (1..<48).compactMap { cal.date(byAdding: .hour, value: $0, to: hour) }
        completion(Timeline(entries: ([Date()] + later).map { Entry(date: $0, data: data) }, policy: .atEnd))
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
    static let teal = pick(0x1B7B64, 0x5FC2A6), gold = pick(0x8E6610, 0xE9C46A), card = pick(0x1F5A4B, 0x16352F)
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

/// «اليوم»: the Hijri date, the day's occasion in its colours, the day's du'a and ziyara.
struct TodayView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    private var day: WidgetData.Day? { entry.data?.day(entry.date) }
    private var sorrow: Bool { day?.occasion != nil && day?.joy == false }
    private var ink: Color { sorrow ? .white : Look.ink }
    private var sub: Color { sorrow ? .white.opacity(0.65) : Look.sub }
    private var accent: Color { sorrow ? Color(white: 0.8) : Look.gold }

    var body: some View {
        Group {
            if let day, !(day.rows.isEmpty && day.hadith == nil && entry.data?.last == nil) {
                switch family {
                case .accessoryInline: Text(verbatim: [day.hijri, day.rows.first?.title].compactMap { $0 }.joined(separator: " · "))
                case .systemSmall: small(day)
                case .systemMedium: medium(day)
                default: large(day)
                }
            } else {
                Text(verbatim: "افتح «تسميع» ليظهر هنا دعاء اليوم").font(Look.ar(14)).foregroundColor(Look.sub)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .foregroundColor(ink)
        .ground(sorrow ? Color(red: 0.07, green: 0.08, blue: 0.09) : Look.bg)
    }

    /// The weekday small over the Hijri date large; under them the occasion, when there is one.
    private func head(_ day: WidgetData.Day, big: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: day.name).font(Look.ar(11.5, bold: true)).foregroundColor(sub)
            Text(verbatim: day.hijri ?? "اليوم").font(Look.ar(big, bold: true)).foregroundColor(accent)
                .lineLimit(1).minimumScaleFactor(0.7)
            if let o = day.occasion {
                Text(verbatim: o).font(Look.ar(11.5, bold: true)).foregroundColor(ink).lineLimit(2).minimumScaleFactor(0.85)
                    .padding(.top, 2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ r: WidgetData.Row, size: CGFloat, lines: Int = 2) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5).fill(accent).frame(width: 3, height: size * 1.5).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: r.label).font(Look.ar(11)).foregroundColor(sub)
                Text(verbatim: r.title).font(Look.ar(size, bold: true)).lineLimit(lines).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func proceed(_ l: WidgetData.Last) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "أكمل من حيث توقّفت").font(Look.ar(11.5, bold: true)).foregroundColor(.white.opacity(0.75))
            Text(verbatim: l.title).font(Look.ar(15, bold: true)).foregroundColor(.white).lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            ProgressView(value: min(1, Double(l.pos) / Double(max(l.total, 1)))).tint(Color(red: 0.37, green: 0.76, blue: 0.65))
                .accessibilityLabel(Text(verbatim: "\(Look.num(l.pos)) من \(Look.num(l.total))"))
            Text(verbatim: "\(Look.num(l.pos * 100 / max(l.total, 1)))٪").font(Look.ar(11, bold: true)).foregroundColor(.white.opacity(0.75))
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private func foot() -> some View {
        HStack {
            if let d = entry.data {
                WeekDots(week: d.week(entry.date), on: sorrow ? .white : Look.teal, off: sub.opacity(0.35))
                Spacer(minLength: 4)
                let s = d.streak(on: entry.date)
                if s > 1 { Text(verbatim: "\(Look.num(s)) أيام متتالية").font(Look.ar(11, bold: true)).foregroundColor(sub).lineLimit(1) }
            }
        }
    }

    private func small(_ day: WidgetData.Day) -> some View {
        let r = day.rows.first
        return VStack(alignment: .leading, spacing: 6) {
            head(day, big: 22)
            Spacer(minLength: 0)
            if day.rows.isEmpty, let l = entry.data?.last { Text(verbatim: l.title).font(Look.ar(15, bold: true)).lineLimit(2) }
            else { ForEach(Array(day.rows.prefix(2).enumerated()), id: \.offset) { row($0.element, size: 14, lines: 1) } }
            foot()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL((r?.title ?? entry.data?.last?.title).map(WidgetData.link(text:)))
    }

    private func medium(_ day: WidgetData.Day) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                head(day, big: 22)
                Spacer(minLength: 0)
                ForEach(Array(day.rows.prefix(day.occasion == nil ? 2 : 1).enumerated()), id: \.offset) { _, r in
                    Link(destination: WidgetData.link(text: r.title)) { row(r, size: 14, lines: 1) }
                }
                foot()
            }
            if let l = entry.data?.last {
                Link(destination: WidgetData.link(text: l.title)) { proceed(l) }.frame(maxWidth: 130)
            } else if let h = day.hadith {
                // Nothing left unfinished: the day's narration fills the second half.
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "رواية اليوم").font(Look.ar(11.5, bold: true)).foregroundColor(sorrow ? sub : Look.teal)
                    Text(verbatim: h.title).font(Look.ar(14)).lineLimit(5).minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func large(_ day: WidgetData.Day) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                head(day, big: 28)
                Spacer()
                if let l = entry.data?.last {
                    Link(destination: WidgetData.link(text: l.title)) { proceed(l) }.frame(width: 150, height: 104)
                }
            }
            ForEach(Array(day.rows.enumerated()), id: \.offset) { _, r in
                Link(destination: WidgetData.link(text: r.title)) { row(r, size: 16, lines: 1) }
            }
            if let h = day.hadith {
                Link(destination: WidgetData.hadithLink) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "رواية اليوم · " + h.label).font(Look.ar(11.5, bold: true)).foregroundColor(sorrow ? sub : Look.teal).lineLimit(1)
                        Text(verbatim: h.title).font(Look.ar(14.5)).lineLimit(3).minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
            foot()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
        if #available(iOSApplicationExtension 17.0, *) { containerBackground(c, for: .widget) }
        // (A Lock Screen widget has no room to give away, and no ground of its own.)
        else if c == .clear { self }
        else { padding(14).background(c) }
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Provider()) { TodayView(entry: $0) }
            .configurationDisplayName(Text(verbatim: "اليوم"))
            .description(Text(verbatim: "التاريخ الهجري ومناسبة اليوم، ودعاؤه وزيارته، وما توقّفت عنده."))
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
