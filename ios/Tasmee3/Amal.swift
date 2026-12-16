import SwiftUI

/// One of the a'mal of the Hijri months (amal.json, from Haqibat al-Mu'min, checked against
/// Mafatih al-Jinan). Most are done, not recited: they get a tick. One whose text is in the app
/// (`open`) opens there to be recited.
struct AmalItem: Decodable {
    let m: Int          // Hijri month, 1 = Muharram
    let n: Int          // the day, or the night before that day; 0 for the whole month
    let k: String       // "night", "day", "month" (all month long) or "sahar" (every dawn)
    let title: String
    var lines: [String]? = nil
    var open: String? = nil
}

enum Amal {
    static let all: [AmalItem] = {
        guard let url = Bundle.main.url(forResource: "amal", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        struct File: Decodable { let items: [AmalItem] }
        return (try? JSONDecoder().decode(File.self, from: data))?.items ?? []
    }()

    static let months = ["محرم", "صفر", "ربيع الأول", "ربيع الآخر", "جمادى الأولى", "جمادى الآخرة",
                         "رجب", "شعبان", "شهر رمضان", "شوال", "ذو القعدة", "ذو الحجة"]

    struct HDate: Equatable { let y: Int, m: Int, d: Int
        var text: String { "\(arNum(d)) \(Amal.months[m - 1])" }
        var key: String { "\(y)-\(m)-\(d)" }
    }

    /// The Hijri date (Umm al-Qura), moved by the reader's correction (`Pref.hijriOffset`).
    static func hijri(_ date: Date) -> HDate {
        let c = Calendar(identifier: .islamicUmmAlQura)
        let off = UserDefaults.standard.integer(forKey: Pref.hijriOffset)
        let x = c.date(byAdding: .day, value: off, to: date) ?? date
        let k = c.dateComponents([.year, .month, .day], from: x)
        return HDate(y: k.year ?? 0, m: k.month ?? 1, d: k.day ?? 1)
    }

    /// A day's a'mal, `shift` days from today: that day, and the night that comes after it
    /// (which, in the Hijri reckoning, belongs to the next day). Before dawn it is the night still on.
    struct Day {
        let day: HDate, night: HDate
        let nightItems: [AmalItem], dayItems: [AmalItem], monthItems: [AmalItem], sahar: [AmalItem]
        var isEmpty: Bool { nightItems.isEmpty && dayItems.isEmpty && monthItems.isEmpty && sahar.isEmpty }
        var count: Int { nightItems.count + dayItems.count }
    }

    static func day(_ shift: Int = 0, now: Date = Date()) -> Day {
        let cal = Calendar.current
        let early = cal.component(.hour, from: now) < 4
        // As the «اليوم» card names them: today, and the night still on before dawn or coming after.
        let base = cal.date(byAdding: .day, value: shift, to: now) ?? now
        let d = hijri(base)
        let n = hijri(early ? base : cal.date(byAdding: .day, value: 1, to: base) ?? base)
        return Day(day: d, night: n,
                   nightItems: all.filter { $0.k == "night" && $0.m == n.m && $0.n == n.d },
                   dayItems: all.filter { $0.k == "day" && $0.m == d.m && $0.n == d.d },
                   monthItems: all.filter { $0.k == "month" && $0.m == d.m },
                   sahar: all.filter { $0.k == "sahar" && $0.m == d.m })
    }
}

/// The a'mal of a day and its night, with a tick for each one done.
struct AmalView: View {
    let texts: [TextItem]
    let onOpen: (TextItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var shift = 0
    @State private var openLines: Set<String> = []
    @AppStorage("amalDone") private var doneList = ""
    @AppStorage(Pref.hijriOffset) private var offset = 0

    var body: some View {
        let a = Amal.day(shift)
        VStack(spacing: 0) {
            header(a)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if a.isEmpty {
                        Text("لا أعمال خاصة لهذا اليوم")
                            .foregroundColor(Theme.sub).frame(maxWidth: .infinity).padding(.top, 50)
                    }
                    group("أعمال ليلة \(a.night.text)", a.nightItems, date: a.night, kind: "night")
                    group("أعمال يوم \(a.day.text)", a.dayItems, date: a.day, kind: "day")
                    group("أعمال السحر في \(Amal.months[a.day.m - 1])", a.sahar, date: a.day, kind: "sahar")
                    group("أعمال \(Amal.months[a.day.m - 1]) العامة", a.monthItems, date: a.day, kind: "month")
                    Text("من «حقيبة المؤمن»، مقابَلةً بـ«مفاتيح الجنان». التاريخ بتقويم أم القرى، ويُعدَّل من الإعدادات إذا اختلفت رؤية الهلال عندكم.")
                        .font(.system(size: 12)).foregroundColor(Theme.sub).padding(.top, 6)
                }
                .padding(20)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .id(offset)
    }

    private func header(_ a: Amal.Day) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text("الأعمال").font(.system(size: 22, weight: .bold)).foregroundColor(Theme.ink)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.soft)
                        .frame(width: 40, height: 40).background(Circle().fill(Theme.raised))
                }
                .accessibilityLabel("إغلاق")
            }
            HStack(spacing: 12) {
                stepButton("chevron.left", "اليوم السابق") { shift -= 1 }
                VStack(spacing: 2) {
                    Text(a.day.text + " " + arNum(a.day.y)).font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.ink)
                    Button { shift = 0 } label: {
                        Text(shift == 0 ? "اليوم" : "العودة إلى اليوم").font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(shift == 0 ? Theme.sub : Theme.teal)
                    }
                    .disabled(shift == 0)
                }
                .frame(maxWidth: .infinity)
                stepButton("chevron.right", "اليوم التالي") { shift += 1 }
            }
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)
    }

    private func stepButton(_ icon: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.soft)
                .frame(width: 44, height: 44).background(Circle().fill(Theme.raised))
        }
        .accessibilityLabel(label)
    }

    @ViewBuilder private func group(_ title: String, _ items: [AmalItem], date: Amal.HDate, kind: String) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 15, weight: .bold)).foregroundColor(Theme.teal)
                    .padding(.bottom, 6).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                        if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                        row(it, key: "\(date.key)|\(kind)|\(i)")
                    }
                }
                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
            }
        }
    }

    private var done: Set<String> { Set(doneList.split(separator: "\n").map(String.init)) }

    private func toggle(_ key: String) {
        var s = done
        if s.contains(key) { s.remove(key) } else { s.insert(key) }
        // Ticks of past years aren't kept.
        let year = String(Amal.hijri(Date()).y)
        doneList = s.filter { $0.hasPrefix(year) || $0.hasPrefix(String((Int(year) ?? 0) - 1)) }.sorted().joined(separator: "\n")
    }

    private func row(_ it: AmalItem, key: String) -> some View {
        let isDone = done.contains(key)
        let text = it.open.flatMap { o in texts.first { $0.title == o } }
        let lines = it.lines ?? []
        let long = lines.joined(separator: " ").count > 160
        let expanded = openLines.contains(key)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Button { toggle(key) } label: {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 24)).foregroundColor(isDone ? Theme.teal : Theme.faint)
                }
                .accessibilityLabel(isDone ? "تمّ" : "لم يتمّ")
                .accessibilityHint("علّمه إذا أدّيته")
                VStack(alignment: .leading, spacing: 6) {
                    Text(it.title).font(.system(size: 16, weight: .semibold)).foregroundColor(isDone ? Theme.sub : Theme.ink)
                    if !lines.isEmpty {
                        Text(lines.joined(separator: "\n"))
                            .font(Theme.text(17)).foregroundColor(Theme.soft).lineSpacing(5)
                            .lineLimit(long && !expanded ? 3 : nil)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if long {
                            Button(expanded ? "أقلّ" : "اقرأ الكل") {
                                if expanded { openLines.remove(key) } else { openLines.insert(key) }
                            }
                            .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.teal)
                        }
                    }
                    if let t = text {
                        Button { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onOpen(t) } } label: {
                            Label("سمّع «\(t.title)»", systemImage: "mic.fill")
                                .font(.system(size: 13.5, weight: .semibold)).foregroundColor(Theme.teal)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Capsule().fill(Theme.tealBg))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}
