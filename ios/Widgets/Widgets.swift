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
        // One entry now, and one at each midnight of the week the app wrote.
        let data = WidgetData.load(), cal = Calendar.current, start = cal.startOfDay(for: Date())
        let later = (1..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        completion(Timeline(entries: ([Date()] + later).map { Entry(date: $0, data: data) }, policy: .atEnd))
    }
}

private enum Look {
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

struct WidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    private var day: WidgetData.Day? { entry.data?.day(entry.date) }

    var body: some View {
        Group {
            if let day, !(day.rows.isEmpty && day.hadith == nil && entry.data?.last == nil) {
                switch family {
                case .systemSmall: small(day)
                case .systemMedium: medium(day)
                default: large(day)
                }
            } else {
                Text(verbatim: "افتح «تسميع» ليظهر هنا دعاء اليوم").font(.system(size: 14)).foregroundColor(Look.sub)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .foregroundColor(Look.ink)
        .ground()
    }

    private func head(_ day: WidgetData.Day) -> some View {
        Text(verbatim: "اليوم " + day.name).font(.system(size: 12, weight: .bold)).foregroundColor(Look.gold)
    }

    private func row(_ r: WidgetData.Row, size: CGFloat, lines: Int = 2) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: r.label).font(.system(size: 11.5)).foregroundColor(Look.sub)
            Text(verbatim: r.title).font(.system(size: size, weight: .semibold)).lineLimit(lines).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func proceed(_ l: WidgetData.Last) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "أكمل من حيث توقّفت").font(.system(size: 11.5, weight: .semibold)).foregroundColor(.white.opacity(0.75))
            Text(verbatim: l.title).font(.system(size: 15, weight: .bold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.8)
            ProgressView(value: min(1, Double(l.pos) / Double(max(l.total, 1)))).tint(Color(red: 0.37, green: 0.76, blue: 0.65))
                .accessibilityLabel(Text(verbatim: "\(Look.num(l.pos)) من \(Look.num(l.total))"))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 14))
    }

    /// Today's du'a (or what the day's card shows first); the whole square opens it.
    private func small(_ day: WidgetData.Day) -> some View {
        let r = day.rows.first
        return VStack(alignment: .leading, spacing: 8) {
            head(day)
            if let r { row(r, size: 18, lines: 3) }
            else if let l = entry.data?.last { row(.init(label: "أكمل من حيث توقّفت", title: l.title), size: 18, lines: 3) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL((r?.title ?? entry.data?.last?.title).map(WidgetData.link(text:)))
    }

    private func medium(_ day: WidgetData.Day) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                head(day)
                ForEach(Array(day.rows.prefix(2).enumerated()), id: \.offset) { _, r in
                    Link(destination: WidgetData.link(text: r.title)) { row(r, size: 15, lines: 1) }
                }
                Spacer(minLength: 0)
            }
            if let l = entry.data?.last {
                Link(destination: WidgetData.link(text: l.title)) { proceed(l) }.frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func large(_ day: WidgetData.Day) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            head(day)
            ForEach(Array(day.rows.enumerated()), id: \.offset) { _, r in
                Link(destination: WidgetData.link(text: r.title)) { row(r, size: 16, lines: 1) }
            }
            if let l = entry.data?.last { Link(destination: WidgetData.link(text: l.title)) { proceed(l) } }
            if let h = day.hadith {
                Link(destination: WidgetData.hadithLink) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "رواية اليوم · " + h.label).font(.system(size: 11.5)).foregroundColor(Look.teal).lineLimit(1)
                        Text(verbatim: h.title).font(.system(size: 15)).lineLimit(3).minimumScaleFactor(0.85)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
            if let d = entry.data, d.words > 0 {
                let s = d.streak(on: entry.date)
                Text(verbatim: (s > 0 ? "أيام متتالية: \(Look.num(s)) · " : "") + "كلمات سمّعتها: \(Look.num(d.words))")
                    .font(.system(size: 11.5)).foregroundColor(Look.sub)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private extension View {
    /// iOS 17 wants the ground named as the container's; before it, the view paints its own.
    @ViewBuilder func ground() -> some View {
        if #available(iOSApplicationExtension 17.0, *) { containerBackground(Look.bg, for: .widget) }
        else { padding(14).background(Look.bg) }
    }
}

@main
struct TasmeeWidgets: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Provider()) { WidgetView(entry: $0) }
            .configurationDisplayName(Text(verbatim: "تسميع"))
            .description(Text(verbatim: "دعاء اليوم وزيارته، وما توقّفت عنده، ورواية اليوم."))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
