import SwiftUI

/// Short narrations to learn by heart, from hadith.json: kept word for word as in the books
/// named in `src`. The Android app reads the same file.
struct Hadith: Codable, Identifiable {
    let title: String
    var cat: String
    let by: String, text: String, src: String
    var id: String { title }
    var item: TextItem { TextItem(cat: "الروايات", title: title, lines: [text]) }
}

enum Hadiths {
    /// Why to learn forty: shown above the list, with its own source.
    struct Top: Codable { let by: String, text: String, src: String }
    private struct File: Codable { let top: Top, items: [Hadith] }
    private static let file = Bundle.main.url(forResource: "hadith", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(File.self, from: $0) }
    static var top: Top? { file?.top }
    /// Those the app came with, and those added since from the control panel's archive.
    private(set) static var all: [Hadith] = merged()

    /// published/hadith: {v, items}, as admin/admin.js writes it.
    private struct Added: Codable { let v: Int; let items: [Hadith] }
    private static var addedFile: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("hadith-added.json")
    }
    private static func saved() -> Added? {
        addedFile.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Added.self, from: $0) }
    }
    private static func merged() -> [Hadith] {
        let mine = file?.items ?? [], have = Set(mine.map(\.title))
        let moved = Config.current?.doors?.moved ?? [:]
        return (mine + (saved()?.items ?? []).filter { !have.contains($0.title) }).map { h in
            guard let door = moved[h.title], !door.isEmpty else { return h }
            var h = h; h.cat = door; return h
        }
    }
    /// After the panel's settings change: a narration may have been moved to another door.
    static func reload() { all = merged() }

    /// Looks for narrations newly added from the panel and keeps them. True when they changed.
    @MainActor static func update() async -> Bool {
        guard let json = await Cloud.text("published/hadith", "json"),
              let new = try? JSONDecoder().decode(Added.self, from: Data(json.utf8)), new.v != saved()?.v,
              let f = addedFile, (try? Data(json.utf8).write(to: f, options: .atomic)) != nil else { return false }
        all = merged()
        return true
    }
}

/// «الروايات»: why to learn them, the forty being learnt, what is due today, and the list.
/// Reciting one to its end without uncovering it makes it known.
struct HadithView: View {
    let refresh: Int
    @Binding var query: String
    @Binding var cat: String
    let onTest: (HadithTest) -> Void
    /// A plan was made.
    let onPlan: () -> Void
    let onOpen: (Hadith) -> Void

    private static let everything = "الكل", mine = "خطتي", learnt = "حفظتها"
    private let all = Hadiths.all
    /// The opening page was passed once.
    @AppStorage("hadithSeen") private var seen = false
    @State private var plan = HadithStore.plan
    @State private var planning = false
    @State private var showDoors = false
    @State private var sharing: SharedPicture?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Logo(size: 38)
                Text("الروايات").font(Theme.text(32, bold: true))
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            if plan == nil && !seen { welcome } else { list }
        }
        .sheet(item: $sharing) { ShareSheet(items: [$0.image]).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $planning) {
            PlanSheet(all: all, round: round) { titles in
                HadithStore.plan = HadithPlan(t: HadithStore.now, titles: titles, round: round)
                plan = HadithStore.plan
                seen = true; cat = Self.everything; query = ""
                onPlan()
            }
        }
        .onChange(of: refresh) { _ in plan = HadithStore.plan }
        .onReceive(Account.shared.$arrived) { _ in plan = HadithStore.plan }
    }

    private var planned: [Hadith] { (plan?.titles ?? []).compactMap { t in all.first { $0.title == t } } }
    private var left: [Hadith] { planned.filter { !Progress.done($0.title) } }
    /// Changing the choice keeps the round; the next one begins when all of this is known.
    private var round: Int { plan.map { left.isEmpty ? $0.round + 1 : $0.round } ?? 1 }

    // MARK: the first time

    private var welcome: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let t = Hadiths.top {
                        Text(verbatim: t.by).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.onTealSoft)
                        Text(verbatim: t.text).font(Theme.text(29)).lineSpacing(8).foregroundColor(Theme.onTeal)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: t.src).font(.system(size: 13)).foregroundColor(Theme.onTealSoft)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(22)
                .background(Theme.tealCard.overlay(Ornament()))
                .clipShape(RoundedRectangle(cornerRadius: 24))
                Text("اختر أربعين رواية تحفظها واحدة بعد أخرى. ويذكّرك التطبيق بمراجعة ما حفظته كلما فتحت هذا القسم.")
                    .font(.system(size: 15)).lineSpacing(6).foregroundColor(Theme.soft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 16)
            }
            .padding(.horizontal, 20).padding(.top, 14)
            VStack(spacing: 4) {
                Button { planning = true } label: { PlanSheet.filled("ابدأ حفظ أربعين حديثاً") }
                Button { withAnimation { seen = true } } label: {
                    Text("تصفّح الروايات أولاً").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.soft)
                        .frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
        }
    }

    // MARK: the list

    private var cats: [String] {
        var out = [Self.everything]
        if plan != nil { out.append(Self.mine) }
        if all.contains(where: { Progress.done($0.title) }) || cat == Self.learnt { out.append(Self.learnt) }
        return out
    }

    /// A door of the books is chosen (not «الكل», the plan or what was learnt).
    private var inDoor: Bool { !cats.contains(cat) }

    private var shown: [Hadith] {
        let q = AR.stripDiacritics(query).trimmingCharacters(in: .whitespaces)
        let from = cat == Self.everything ? all : cat == Self.mine ? planned
            : cat == Self.learnt ? all.filter { Progress.done($0.title) } : all.filter { $0.cat == cat }
        return q.isEmpty ? from : from.filter { AR.stripDiacritics([$0.title, $0.by, $0.text, $0.src].joined(separator: " ")).contains(q) }
    }

    private var list: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(Theme.sub)
                TextField("", text: $query, prompt: Text("ابحث في الروايات").foregroundColor(Theme.faint)).startsRight()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(Theme.sub) }
                        .accessibilityLabel("مسح البحث")
                }
            }
            .padding(.horizontal, 14).frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .padding(.horizontal, 20).padding(.top, 12)
            chips
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if cat == Self.everything, query.isEmpty {
                        card
                        if let d = Config.hadithOfDay(Hadiths.all) {
                            heading("رواية اليوم")
                            row(d)
                        }
                        let due = HadithStore.due.count
                        if due > 0 {
                            action("arrow.counterclockwise", "حان وقت المراجعة", "روايات حفظتها وتحتاج أن تسمّعها اليوم: \(arNum(due))") { onTest(.review) }
                        }
                        if let n = left.first {
                            heading("التالية في خطتك")
                            row(n)
                            heading("كل الروايات")
                        }
                    }
                    ForEach(shown) { h in row(h) }
                    if shown.isEmpty {
                        Text(cat == Self.learnt && query.isEmpty ? "لم تحفظ أي رواية حتى الآن" : "لا توجد رواية فيها هذه الكلمات")
                            .foregroundColor(Theme.sub).frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
                .shrinksBar()
            }
            // Another category starts from its top.
            .id(cat)
        }
    }

    private var chips: some View {
        ScrollViewReader { bar in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(cats, id: \.self) { c in PlanSheet.chip(c, on: cat == c) { cat = c } }
                    // The doors are many and will be more: one chip opens them all, and carries the name of the one chosen.
                    Button { showDoors = true } label: {
                        HStack(spacing: 6) {
                            Text(inDoor ? cat : "الأبواب").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                        }
                        .foregroundColor(inDoor ? Theme.bg : Theme.soft)
                        .padding(.horizontal, 15).frame(height: 38)
                        .background(Capsule().fill(inDoor ? Theme.ink : Theme.card).overlay(Capsule().stroke(inDoor ? Color.clear : Theme.line)))
                    }
                    .id("doors")
                    .accessibilityLabel(inDoor ? "الباب: \(cat)" : "الأبواب")
                    .accessibilityHint("يفتح قائمة الأبواب")
                }
                .padding(.horizontal, 20)
            }
            .onChange(of: cat) { c in withAnimation { bar.scrollTo(cats.contains(c) ? c : "doors") } }
        }
        .padding(.vertical, 12)
        .sheet(isPresented: $showDoors) { DoorsSheet(all: all, current: cat) { cat = $0 } }
    }

    private func heading(_ t: String) -> some View {
        Text(t).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub).padding(.top, 6)
    }

    private var card: some View {
        let total = planned.count, known = total - left.count
        return VStack(alignment: .leading, spacing: 10) {
            if let t = Hadiths.top {
                Text(verbatim: t.by).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.onTealSoft)
                Text(verbatim: t.text).font(Theme.text(21)).lineSpacing(4).foregroundColor(Theme.onTeal)
                Text(verbatim: t.src).font(.system(size: 12)).foregroundColor(Theme.onTealSoft)
            }
            if plan != nil {
                HStack(spacing: 10) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.12))
                            Capsule().fill(Color(hex: 0x5FC2A6)).frame(width: g.size.width * Double(known) / Double(max(1, total)))
                        }
                    }
                    .frame(height: 5)
                    Text("حفظت \(arNum(known)) من \(arNum(total))").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.onTeal)
                }
                .padding(.top, 4)
                if left.isEmpty { Text("ما شاء الله، أتممت خطتك").font(Theme.text(20, bold: true)).foregroundColor(Theme.onTeal) }
            }
            Button { planning = true } label: {
                Text(plan == nil ? "ابدأ حفظ أربعين حديثاً" : left.isEmpty ? "ابدأ خطة جديدة" : "غيّر خطتي")
                    .font(.system(size: 14.5, weight: .bold)).foregroundColor(Theme.onTeal)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 13).fill(Color.white.opacity(0.12)))
                    .contentShape(Rectangle())
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.tealCard.overlay(Ornament()))
        .clipShape(RoundedRectangle(cornerRadius: 22))
    }

    private func action(_ icon: String, _ title: String, _ sub: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundColor(Theme.gold)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 15.5, weight: .bold))
                    Text(sub).font(.system(size: 13)).foregroundColor(Theme.sub).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.faint)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.gold.opacity(0.5)))
            .contentShape(Rectangle())
        }
    }

    private func row(_ h: Hadith) -> some View {
        Button { onOpen(h) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(verbatim: h.by).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.teal)
                    Spacer(minLength: 8)
                    if Progress.done(h.title) {
                        Text("حفظتها ✓").font(.system(size: 12.5, weight: .semibold)).foregroundColor(Theme.gold)
                    }
                }
                Text(verbatim: h.text).font(Theme.text(22)).lineSpacing(4).foregroundColor(Theme.ink)
                    .multilineTextAlignment(.leading)
                Text(verbatim: h.src).font(.system(size: 12)).foregroundColor(Theme.sub).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
            .contentShape(Rectangle())
        }
        .accessibilityHint("افتحها للتسميع")
        .contextMenu {
            Button { sharing = SharedPicture(h) } label: { Label("مشاركة", systemImage: "square.and.arrow.up") }
        }
    }
}

/// Which narrations to learn: from everything, from some categories, or one by one.
struct PlanSheet: View {
    let all: [Hadith]
    let round: Int
    let onDone: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss

    private enum From { case all, cats, own }
    @State private var from = From.all
    @State private var cats: Set<String> = []
    @State private var own: [String] = []

    private var names: [String] {
        var out: [String] = []
        for h in all where !out.contains(h.cat) { out.append(h.cat) }
        return out
    }

    private var chosen: [String] {
        if from == .own { return own }
        return HadithPlan.pick(from == .all ? all : all.filter { cats.contains($0.cat) }, round: round) { Progress.done($0) }
    }

    var body: some View {
        let chosen = self.chosen
        VStack(spacing: 0) {
            HStack {
                Text("ماذا تريد أن تحفظ؟").font(.system(size: 21, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.soft)
                        .frame(width: 44, height: 44).background(Circle().fill(Theme.raised))
                }
                .accessibilityLabel("إغلاق")
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    option(.all, "مشكّلة من كل الأقسام", "روايات متنوعة من كل قسم")
                    option(.cats, "من أقسام أختارها", "قسم واحد أو أكثر")
                    if from == .cats {
                        ForEach(names, id: \.self) { c in
                            tick(cats.contains(c), c, "عدد الروايات: \(arNum(all.filter { $0.cat == c }.count))") {
                                if cats.contains(c) { cats.remove(c) } else { cats.insert(c) }
                            }
                        }
                    }
                    option(.own, "أختار الروايات بنفسي", "حتى أربعين رواية")
                    if from == .own {
                        ForEach(all) { h in
                            let on = own.contains(h.title)
                            tick(on, h.text, h.by, text: true) {
                                if on { own.removeAll { $0 == h.title } } else if own.count < HadithPlan.size { own.append(h.title) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 16)
            }
            VStack(spacing: 8) {
                if from != .own, chosen.isEmpty, from == .all || !cats.isEmpty {
                    Text("حفظت كل الروايات الموجودة هنا.").font(.system(size: 13.5)).foregroundColor(Theme.orange)
                } else {
                    Text("عدد الروايات في خطتك: \(arNum(chosen.count))").font(.system(size: 13.5)).foregroundColor(Theme.sub)
                }
                Button { onDone(chosen); dismiss() } label: { Self.filled("ابدأ الحفظ") }
                    .disabled(chosen.isEmpty).opacity(chosen.isEmpty ? 0.5 : 1)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
        .foregroundColor(Theme.ink)
        .readable()
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func option(_ f: From, _ title: String, _ sub: String) -> some View {
        let on = from == f
        return Button { from = f } label: {
            HStack(spacing: 12) {
                Circle().strokeBorder(on ? Theme.teal : Theme.faint, lineWidth: on ? 6 : 2).frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Text(sub).font(.system(size: 12.5)).foregroundColor(Theme.sub)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(minHeight: 64)
            .background(RoundedRectangle(cornerRadius: 16).fill(on ? Theme.tealBg : Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Theme.teal : Theme.line, lineWidth: on ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func tick(_ on: Bool, _ title: String, _ sub: String, text: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 21)).foregroundColor(on ? Theme.teal : Theme.faint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(text ? Theme.text(19) : .system(size: 15, weight: .semibold)).multilineTextAlignment(.leading)
                    Text(sub).font(.system(size: 12.5)).foregroundColor(Theme.sub)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 54)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    static func filled(_ t: String) -> some View {
        Text(t).font(.system(size: 15.5, weight: .bold)).foregroundColor(Theme.bg)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.ink))
    }

    static func chip(_ t: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 14, weight: .semibold)).foregroundColor(on ? Theme.bg : Theme.soft)
                .padding(.horizontal, 15).frame(height: 38)
                .background(Capsule().fill(on ? Theme.ink : Theme.card).overlay(Capsule().stroke(on ? Color.clear : Theme.line)))
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Every door of the narrations, in a few groups, with a search: opened from the «الأبواب» chip.
private struct DoorsSheet: View {
    let all: [Hadith]
    let current: String
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    /// The groups folded away under their headings, a line each.
    @AppStorage("foldedDoors") private var foldedList = ""
    private var folded: Set<String> { Set(foldedList.split(separator: "\n").map(String.init)) }
    private struct Groups: Decodable { let groups: [Config.Doors.Group] }
    private static let shipped: [Config.Doors.Group] = Bundle.main.url(forResource: "hadithGroups", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Groups.self, from: $0) }?.groups ?? []
    /// The panel's arrangement when it published one, else the app's own.
    private static var groups: [Config.Doors.Group] {
        if let g = Config.current?.doors?.groups, !g.isEmpty { return g }
        return shipped
    }

    /// The groups with the doors that have narrations, and «أخرى» for a door no group names.
    private var sections: [(String, [(String, Int)])] {
        var count: [String: Int] = [:], order: [String] = []
        for h in all { if count[h.cat] == nil { order.append(h.cat) }; count[h.cat, default: 0] += 1 }
        let q = AR.stripDiacritics(query).trimmingCharacters(in: .whitespaces)
        func keep(_ c: String) -> Bool { count[c] != nil && (q.isEmpty || AR.stripDiacritics(c).contains(q)) }
        let groups = Self.groups
        var out = groups.map { ($0.name, $0.cats.filter(keep).map { ($0, count[$0] ?? 0) }) }
        let named = Set(groups.flatMap(\.cats))
        out.append(("أخرى", order.filter { !named.contains($0) && keep($0) }.map { ($0, count[$0] ?? 0) }))
        return out.filter { !$0.1.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("الأبواب").font(.system(size: 22, weight: .bold))
                Spacer()
                Button("تم") { dismiss() }.font(.system(size: 15, weight: .bold)).foregroundColor(Theme.bg)
                    .padding(.horizontal, 18).frame(minHeight: 44).background(Capsule().fill(Theme.ink))
            }
            .padding(.horizontal, 20).padding(.top, 18)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundColor(Theme.sub)
                TextField("ابحث عن باب", text: $query).startsRight().font(.system(size: 16)).submitLabel(.search)
            }
            .padding(.horizontal, 14).frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .padding(.horizontal, 20).padding(.vertical, 12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(sections, id: \.0) { name, doors in
                        // Folded only while not searching: a search shows every door it finds.
                        let shut = query.isEmpty && folded.contains(name)
                        Button {
                            var f = folded
                            if f.remove(name) == nil { f.insert(name) }
                            withAnimation(.easeInOut(duration: 0.2)) { foldedList = f.sorted().joined(separator: "\n") }
                        } label: {
                            HStack {
                                Text(name).font(.system(size: 14, weight: .bold)).foregroundColor(Theme.teal)
                                Spacer()
                                Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundColor(Theme.teal)
                                    .rotationEffect(.degrees(shut ? 90 : 0))
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityValue(shut ? "مطويّة" : "مفتوحة")
                        ForEach(shut ? [] : doors, id: \.0) { door, n in
                            Button { onPick(door); dismiss() } label: {
                                HStack {
                                    Text(door).font(.system(size: 16.5)).foregroundColor(Theme.ink)
                                    Spacer()
                                    Text(arNum(n)).font(.system(size: 13)).foregroundColor(Theme.sub)
                                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundColor(Theme.teal)
                                        .opacity(door == current ? 1 : 0)
                                }
                                .frame(minHeight: 48).contentShape(Rectangle())
                            }
                            .accessibilityLabel("\(door)، \(arNum(n)) رواية")
                            .accessibilityAddTraits(door == current ? .isSelected : [])
                            Rectangle().fill(Theme.hairline).frame(height: 1)
                        }
                    }
                    if sections.isEmpty {
                        Text("لا باب بهذا الاسم").font(.system(size: 15)).foregroundColor(Theme.sub)
                            .frame(maxWidth: .infinity).padding(.top, 40)
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 30)
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .foregroundColor(Theme.ink)
        // A sheet does not take the app's direction with it.
        .environment(\.layoutDirection, .rightToLeft)
    }
}
