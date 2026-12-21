import SwiftUI

/// One of the a'mal of the Hijri months (amal.json). Most are done, not recited: they get a tick. One whose text is in the app
/// (`open`) opens there to be recited.
struct AmalItem: Decodable {
    let m: Int          // Hijri month, 1 = Muharram
    let n: Int          // the day, or the night before that day; 0 for the whole month
    let k: String       // "night", "day", "month" (all month long) or "sahar" (every dawn)
    let title: String
    var lines: [String]? = nil
    var open: String? = nil
    /// What the panel names it by.
    var id: String { "\(m)|\(n)|\(k)|\(title)" }
}

enum Amal {
    /// The app's own, less what the panel took out (`amal.off`, by id), with what it added or rewrote (`amal.set`).
    static var all: [AmalItem] {
        guard let e = Config.current?.amal else { return shipped }
        // The calendar asks hundreds of times a draw.
        if let k = kept, k.stamp == Config.stamp { return k.items }
        let off = Set(e.off ?? [])
        let items = shipped.filter { !off.contains($0.id) } + (e.set ?? [])
        kept = (Config.stamp, items)
        return items
    }
    private static var kept: (stamp: Int, items: [AmalItem])?

    static let shipped: [AmalItem] = {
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

    private static let umq = Calendar(identifier: .islamicUmmAlQura)

    /// Days from Umm al-Qura: the control panel's (set each month once the crescent is sighted),
    /// unless the reader chose otherwise in the settings (`Pref.hijriMode`).
    static var offset: Int {
        let mode = UserDefaults.standard.string(forKey: Pref.hijriMode) ?? "auto"
        return mode == "auto" ? (Config.current?.hijri ?? 0) : (Int(mode) ?? 0)
    }

    /// A correction chosen before there was «تلقائي» stays the reader's choice.
    static func migrate() {
        let d = UserDefaults.standard
        guard d.string(forKey: Pref.hijriMode) == nil else { return }
        let old = d.integer(forKey: Pref.hijriOffset)
        if old != 0 { d.set(String(old), forKey: Pref.hijriMode) }
    }

    /// The Hijri date (Umm al-Qura), moved by `offset`.
    static func hijri(_ date: Date) -> HDate {
        let x = umq.date(byAdding: .day, value: offset, to: date) ?? date
        let k = umq.dateComponents([.year, .month, .day], from: x)
        return HDate(y: k.year ?? 0, m: k.month ?? 1, d: k.day ?? 1)
    }

    /// How many days from today a Hijri date is.
    static func shift(to h: HDate, now: Date = Date()) -> Int {
        guard let g = umq.date(from: DateComponents(year: h.y, month: h.m, day: h.d)),
              let x = umq.date(byAdding: .day, value: -offset, to: g) else { return 0 }
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: x)).day ?? 0
    }

    /// Which day of the week the day `shift` days from today is: 0 is Sunday.
    static func weekday(_ shift: Int, now: Date = Date()) -> Int {
        let cal = Calendar.current
        return cal.component(.weekday, from: cal.date(byAdding: .day, value: shift, to: now) ?? now) - 1
    }

    /// The days of a Hijri month: 29 or 30.
    static func length(y: Int, m: Int) -> Int {
        guard let g = umq.date(from: DateComponents(year: y, month: m, day: 1)) else { return 30 }
        return umq.range(of: .day, in: .month, for: g)?.count ?? 30
    }

    /// Whether a day (or the night before it) has a'mal of its own.
    static func hasItems(m: Int, d: Int) -> Bool {
        all.contains { $0.m == m && $0.n == d && ($0.k == "day" || $0.k == "night") }
    }

    /// The ticks' keys of a month's own days and nights, up to day `through`.
    static func monthKeys(y: Int, m: Int, through: Int) -> [String] {
        (1...max(1, through)).flatMap { d -> [String] in
            let date = HDate(y: y, m: m, d: d)
            return ["night", "day"].flatMap { k in
                all.filter { $0.k == k && $0.m == m && $0.n == d }.indices.map { "\(date.key)|\(k)|\($0)" }
            }
        }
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
    /// An item read in full takes the reader's size, changed here with two fingers as in the reading screen.
    @AppStorage(Pref.fontSize) private var fontSize = 27.0
    @State private var pinchFrom: Double?
    @AppStorage("amalDone") private var doneList = ""
    @AppStorage(Pref.hijriMode) private var mode = "auto"
    @State private var picking = false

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
                    Text("التاريخ يتبع رؤية الهلال كما تُضبط في التطبيق، ويمكنك تعديله من الإعدادات.")
                        .font(.system(size: 12)).foregroundColor(Theme.sub).padding(.top, 6)
                }
                .padding(20)
            }
            // Two fingers make the text read in full larger or smaller.
            .simultaneousGesture(MagnificationGesture()
                .onChanged { scale in
                    let from = pinchFrom ?? fontSize
                    pinchFrom = from
                    fontSize = min(max((from * Double(scale)).rounded(), Pref.fontRange.lowerBound), Pref.fontRange.upperBound)
                }
                .onEnded { _ in pinchFrom = nil })
        }
        .background(Theme.bg.ignoresSafeArea())
        .id(mode)
        // A sheet doesn't take the app's direction.
        .environment(\.layoutDirection, .rightToLeft)
        .sheet(isPresented: $picking) {
            AmalCalendar(start: a.day) { h in shift = Amal.shift(to: h); picking = false }
                .presentationDetents([.medium, .large])
        }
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
                // From right to left, as the days go: back on the right, on to the next day on the left.
                stepButton("chevron.right", "اليوم السابق") { shift -= 1 }
                VStack(spacing: 2) {
                    Button { picking = true } label: {
                        HStack(spacing: 5) {
                            Text(Today.days[Amal.weekday(shift)] + " " + a.day.text + " " + arNum(a.day.y)).font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.ink)
                            Image(systemName: "calendar").font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.teal)
                        }
                    }
                    .accessibilityHint("اختر شهراً ويوماً")
                    Button { shift = 0 } label: {
                        Text(shift == 0 ? "اليوم" : "العودة إلى اليوم").font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(shift == 0 ? Theme.sub : Theme.teal)
                    }
                    .disabled(shift == 0)
                }
                .frame(maxWidth: .infinity)
                stepButton("chevron.left", "اليوم التالي") { shift += 1 }
            }
            progress(a)
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)
    }

    /// How much of what this day shows is ticked.
    @ViewBuilder private func progress(_ a: Amal.Day) -> some View {
        let keys = [(a.nightItems, a.night, "night"), (a.dayItems, a.day, "day"), (a.sahar, a.day, "sahar"), (a.monthItems, a.day, "month")]
            .flatMap { items, d, k in items.indices.map { "\(d.key)|\(k)|\($0)" } }
        if !keys.isEmpty {
            let n = keys.filter(done.contains).count
            HStack(spacing: 10) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.raised)
                        Capsule().fill(Theme.teal).frame(width: g.size.width * Double(n) / Double(keys.count))
                    }
                }
                .frame(height: 6)
                Text("\(arNum(n * 100 / keys.count))٪").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.teal)
                    .frame(minWidth: 40, alignment: .trailing)
            }
            .animation(.easeInOut(duration: 0.25), value: n)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("أُنجز \(arNum(n)) من \(arNum(keys.count))")
        }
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
                    Text(verbatim: it.title).font(.system(size: 16, weight: .semibold)).foregroundColor(isDone ? Theme.sub : Theme.ink)
                    if !lines.isEmpty {
                        Text(verbatim: lines.joined(separator: "\n"))
                            // (Opened in full it is read, not glanced at: the reader's own size, in ink.)
                            .font(Theme.text(long && expanded ? fontSize : 17))
                            .foregroundColor(long && expanded ? Theme.ink : Theme.soft).lineSpacing(long && expanded ? 9 : 5)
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
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

/// Any day of the Hijri year, as in a calendar: the month, then the day. A dot marks a day
/// (or the night before it) that has a'mal of its own.
struct AmalCalendar: View {
    let start: Amal.HDate
    let onPick: (Amal.HDate) -> Void
    @State private var y = 0
    @State private var m = 1
    @AppStorage("amalDone") private var doneList = ""
    private let today = Amal.hijri(Date())

    /// How much of the month's own a'mal is ticked: the days gone by of this month, all of a past one.
    @ViewBuilder private var commitment: some View {
        let now = (y, m) == (today.y, today.m)
        let past = y < today.y || (y == today.y && m < today.m)
        let keys = now || past ? Amal.monthKeys(y: y, m: m, through: now ? today.d : Amal.length(y: y, m: m)) : []
        if !keys.isEmpty {
            let done = Set(doneList.split(separator: "\n").map(String.init))
            let n = keys.filter(done.contains).count
            VStack(alignment: .leading, spacing: 6) {
                Text(now ? "التزامك في \(Amal.months[m - 1]) حتى اليوم" : "التزامك في \(Amal.months[m - 1])")
                    .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.soft)
                HStack(spacing: 10) {
                    ProgressView(value: Double(n), total: Double(keys.count)).tint(Theme.teal)
                    Text("\(arNum(n * 100 / keys.count))٪").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.teal)
                }
                Text("\(arNum(n)) من \(arNum(keys.count)) من أعمال الأيام والليالي").font(.system(size: 12)).foregroundColor(Theme.sub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .accessibilityElement(children: .combine)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Button { y -= 1 } label: { Image(systemName: "chevron.right").frame(width: 40, height: 40) }
                        .accessibilityLabel("السنة السابقة")
                    Spacer()
                    Text("\(arNum(y)) هـ").font(.system(size: 18, weight: .bold)).foregroundColor(Theme.ink)
                    Spacer()
                    Button { y += 1 } label: { Image(systemName: "chevron.left").frame(width: 40, height: 40) }
                        .accessibilityLabel("السنة التالية")
                }
                .font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.soft)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(1...12, id: \.self) { k in
                        Button { m = k } label: {
                            Text(Amal.months[k - 1]).font(.system(size: 14, weight: .semibold))
                                .foregroundColor(m == k ? Theme.bg : Theme.ink)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(RoundedRectangle(cornerRadius: 11).fill(m == k ? Theme.teal : Theme.card))
                        }
                        .accessibilityAddTraits(m == k ? .isSelected : [])
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                    ForEach(Today.days, id: \.self) { n in
                        Text(n).font(.system(size: 11.5, weight: .semibold)).foregroundColor(Theme.sub)
                            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                    }
                    // The first of the month under its day of the week.
                    // (Their ids are below zero, apart from the days'.)
                    ForEach((0..<Amal.weekday(Amal.shift(to: Amal.HDate(y: y, m: m, d: 1)))).map { -1 - $0 }, id: \.self) { _ in Color.clear.accessibilityHidden(true) }
                    ForEach(1...Amal.length(y: y, m: m), id: \.self) { d in
                        let isToday = today == Amal.HDate(y: y, m: m, d: d)
                        Button { onPick(Amal.HDate(y: y, m: m, d: d)) } label: {
                            VStack(spacing: 3) {
                                Text(arNum(d)).font(.system(size: 16, weight: isToday ? .bold : .medium))
                                    .foregroundColor(isToday ? Theme.bg : Theme.ink)
                                Circle().fill(Amal.hasItems(m: m, d: d) ? (isToday ? Theme.bg : Theme.gold) : .clear).frame(width: 5, height: 5)
                            }
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(RoundedRectangle(cornerRadius: 10).fill(isToday ? Theme.teal : Theme.card))
                        }
                        .accessibilityLabel("\(arNum(d)) \(Amal.months[m - 1])" + (Amal.hasItems(m: m, d: d) ? "، فيه أعمال" : ""))
                    }
                }
                Text("النقطة: يوم أو ليلة لها أعمال خاصة").font(.system(size: 12)).foregroundColor(Theme.sub)
                commitment
            }
            .padding(20)
        }
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear { y = start.y; m = start.m }
    }
}
