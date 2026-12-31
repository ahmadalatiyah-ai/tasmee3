import SwiftUI
import UIKit

/// Root: the list of texts, and the reading screen on top of it.
struct ContentView: View {
    @StateObject private var session = Session()
    @StateObject private var voice = Voice()
    @StateObject private var speech = SpeechEngine()
    @State private var texts: [TextItem] = []
    @State private var bundled: [TextItem] = []
    @State private var userTexts: [TextItem] = []
    /// A text just added; the reader asked whether it should be offered to everyone; the text being offered.
    @State private var added: TextItem?
    @State private var asking: TextItem?
    @State private var offering: TextItem?
    @State private var showAdd = false
    @State private var showAmal = false
    @State private var notice = Config.notice()
    @State private var occasion = Occasions.today()
    @Namespace private var tabMark
    @Namespace private var catMark
    @Namespace private var subMark
    @State private var pop: Occasion?
    @State private var offerNotices = false
    /// Asking whether the mushaf's pages may come on mobile data.
    @State private var askMobile = false
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var deleting: TextItem?
    @State private var bin: [UserTexts.Gone] = []
    @State private var wordCounts: [String: Int] = [:]
    @State private var current: TextItem?
    @State private var heardBy: HeardBy?
    @State private var quiz: QuizStart?
    @State private var hafz: TextItem?
    @State private var reading = false
    @State private var inHadith = false
    /// How the narrations were left: kept while one is open.
    @State private var hadithQuery = ""
    @State private var hadithCat = "الكل"
    /// The narration being recited, when it is one.
    @State private var hadith: Hadith?
    @State private var showSettings = false
    @AppStorage("useHints") private var useHints = true
    @AppStorage("onDevice") private var onDevice = false
    @AppStorage("autoSkip") private var autoSkip = false
    @AppStorage("strict") private var strict = false
    @State private var query = ""
    @State private var favs = Favourites.all
    @State private var cat = "الكل"
    /// The sub-section chosen under a section; nil is «الكل».
    @State private var sub: String?
    /// Under «القرآن الكريم»: the ajza' rather than the surahs.
    @AppStorage("quranByJuz") private var byJuz = false
    /// The Ma'sumin (or cities) whose texts are folded away under their heading, a line each.
    @AppStorage("foldedGroups") private var foldedList = ""
    /// Read so the «اليوم» card shows the new Hijri date as soon as it is changed in the settings.
    @AppStorage(Pref.hijriMode) private var hijriMode = "auto"
    /// Bumped when coming back from reading, so saved progress shows on the list.
    @State private var refresh = 0
    /// A newer list was downloaded while reading; it shows once the reader is back.
    @State private var newList = false
    @ObservedObject private var account = Account.shared
    @Environment(\.scenePhase) private var phase

    /// Wide enough (an open folding phone, an iPad) for the list to stay beside the text.
    @State private var wide = false
    /// The list beside the text, rather than under it.
    private var beside: Bool { wide && reading && !listHidden }
    /// On a wide screen the list folds away while a text is read, until asked back.
    @AppStorage("listHidden") private var listHidden = true
    private static let listWidth: CGFloat = 340

    var body: some View {
        ZStack(alignment: .leading) {
            Theme.bg.ignoresSafeArea()
                .background(GeometryReader { g in
                    Color.clear.onAppear { wide = g.size.width >= 700 }.onChange(of: g.size.width) { wide = $0 >= 700 }
                })
            // The lists stay underneath while reading, so coming back finds them where they were left.
            VStack(spacing: 0) {
                // One container, so both lists share the one bar below and its mark can slide
                // (a Group would give each list a bar of its own).
                ZStack {
                    if inHadith {
                        HadithView(refresh: refresh, query: $hadithQuery, cat: $hadithCat,
                                   onTest: { speech.stop(); quiz = QuizStart(hadith: $0) },
                                   onPlan: { account.sync() }) { open($0.item, hadith: $0) }
                    } else { home }
                }
                .readable()
                // Floats over the lists, which pass under it.
                .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar.frame(height: 68, alignment: .bottom) }
            }
            .frame(width: beside ? Self.listWidth : nil)
            .opacity(reading && !beside ? 0 : 1)
            .allowsHitTesting(!reading || beside)
            .accessibilityHidden(reading && !beside)
            if reading, let t = current {
                ReadingView(session: session, speech: speech, voice: voice, item: t, hadith: hadith, refresh: refresh,
                            onTest: { quiz = QuizStart(text: t, range: $0) }, onHafz: { ArabicEar.shared.prepare(); hafz = t }, wide: wide) {
                    withAnimation(.easeInOut(duration: 0.25)) { reading = false; refresh += 1 }
                }
                // Another text chosen from the list beside it starts afresh.
                .id(t.title + (hadith?.text ?? ""))
                .background(Theme.bg.ignoresSafeArea())
                .padding(.leading, beside ? Self.listWidth : 0)
                .transition(wide ? .opacity : .move(edge: .leading))
            }
            if let o = pop { OccasionPop(occasion: o) { withAnimation(.easeOut(duration: 0.2)) { pop = nil } }.transition(.opacity).zIndex(5) }
        }
        .foregroundColor(Theme.ink)
        .tour(Config.tour(Tour.home), key: Tour.homeKey,
              active: !reading && !inHadith && !showSettings && quiz == nil && hafz == nil && cat == "الكل" && UserDefaults.standard.string(forKey: "openText") == nil) {
            offerNotices = !UserDefaults.standard.bool(forKey: Notices.onKey)
        }
        .sheet(isPresented: $offerNotices) {
            NoticesOffer { offerNotices = false }.presentationDetents([.height(380 * Font.grown), .large])
        }
        .sheet(isPresented: $askMobile) { MushafOffer().presentationDetents([.height(340 * Font.grown)]) }
        .onAppear(perform: setup)
        .onAppear(perform: greet)
        // The screen stays lit while it listens: a reader does not touch it.
        .onChange(of: speech.listening) { UIApplication.shared.isIdleTimerDisabled = $0 }
        .onChange(of: phase) { now in 
            if now == .active { checkCatalog(); greet(); if inQuran { MushafFonts.shared.enter { askMobile = true } } }
            if now != .inactive { account.sync() }
            if now == .background { feedWidgets() }
        }
        .onChange(of: cat) { _ in if inQuran { MushafFonts.shared.enter { askMobile = true } } }
        .onChange(of: reading) { on in
            if !on { showNewList(); account.sync(); feedWidgets(); Notices.schedule() }
        }
        .onOpenURL { url in
            // From a widget: a text by its title, or the narrations.
            guard url.scheme == "tasmee3" else { return }
            if url.host == "hadith" { if Config.on("hadith") { inHadith = true } }
            else if url.host == "amal" { if Config.on("amal") { showSettings = false; showAmal = true } }
            else if url.host == "today" {
                let k = url.query == "k=ziyara" ? "ziyarat" : "duas"
                if let item = Today.items(k, texts).first?.1 { showSettings = false; showAmal = false; inHadith = false; open(item) }
            }
            else if let t = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "t" })?.value,
                    let item = texts.first(where: { $0.title == t }) {
                showSettings = false; showAmal = false
                inHadith = false
                open(item)
            }
        }
        .onChange(of: account.arrived) { _ in
            // Your own texts at once, so adding one now can't undo what came.
            userTexts = UserTexts.load()
            bin = UserTexts.bin()
            favs = Favourites.all
            rebuild()
            newList = true
            showNewList()
        }
        .sheet(isPresented: $showSettings, onDismiss: { applySettings(); Notices.schedule(); greet() }) {
            SettingsView(useHints: $useHints, onDevice: $onDevice, autoSkip: $autoSkip, strict: $strict, session: session)
        }
        .fullScreenCover(item: $quiz, onDismiss: {
            heardBy?.session = session
            heardBy?.prompt = nil
            refresh += 1
            account.sync()
            showNewList()
        }) { q in
            if let h = heardBy { QuizView(start: q, texts: texts, speech: speech, heardBy: h) }
        }
        .fullScreenCover(item: $hafz, onDismiss: { heardBy?.session = session; refresh += 1 }) { t in
            if let h = heardBy { HafzView(item: t, speech: speech, heardBy: h) }
        }
        .sheet(isPresented: $showAmal) {
            AmalView(texts: texts) { open($0) }
        }
        .sheet(isPresented: $showAdd, onDismiss: { if let t = added { added = nil; asking = t } }) {
            AddTextView(taken: Set(texts.map(\.title))) { t in
                userTexts.append(t)
                UserTexts.save(userTexts)
                account.sync()
                rebuild()
                cat = "نصوصي"
                inHadith = false
                open(t)
                if Report.canOffer(t) { added = t }
            }
        }
        .alert("هل تود أن يُنشر هذا النص للجميع؟", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { t in
            Button("نعم، أرسله إليكم") { offering = t }
            Button("لا، شكراً", role: .cancel) {}
        } message: { _ in Text("يصلنا النص لنراجعه، وقد نضيفه إلى التطبيق.") }
        .sheet(item: $offering) { OfferTextView(item: $0) }
        .confirmationDialog("هل تريد حذف «\(deleting?.title ?? "")»؟", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("حذف", role: .destructive) {
                if let d = deleting {
                    bin = [UserTexts.Gone(at: Date(), item: d)] + UserTexts.bin()
                    UserTexts.setBin(bin)
                    userTexts.removeAll { $0.title == d.title }
                    UserTexts.save(userTexts)
                    Progress.clear(d.title)
                    // (Another text given the same name starts clean.)
                    for k in ["weak.", "hard.", "hafz2."] { UserDefaults.standard.removeObject(forKey: k + d.title) }
                    if favs.contains(d.title) { Favourites.toggle(d.title); favs = Favourites.all }
                    if current?.title == d.title { current = nil; session.words = [] }
                    account.sync()
                    rebuild()
                }
                deleting = nil
            }
            Button("إلغاء", role: .cancel) { deleting = nil }
        } message: { Text("يبقى في «المحذوفة» على هذا الجهاز ٣٠ يوماً، ثم يُحذف نهائياً. ولا يعود معه تقدّمك فيه.") }
    }

    // MARK: home

    /// The sections of the texts there are: sections.json, then any other category.
    private var sections: [Sections.Section] { Sections.arrange(bundled.filter { !isUser($0) }) }

    private var cats: [String] {
        var seen = ["الكل", "المفضلة"]
        // The reader's own texts, unless the panel hid them.
        if Config.current?.userTexts != false { seen.append("نصوصي") }
        return seen + sections.map(\.name).filter { $0 != Self.quran }
    }

    /// The Qur'an has its own place in the bottom bar, not among the sections above the list.
    private static let quran = "القرآن الكريم"
    private var inQuran: Bool { cat == Self.quran }

    private var section: Sections.Section? { sections.first { $0.name == cat } }

    private func restore(_ g: UserTexts.Gone) {
        // Another text may have taken its title since.
        let taken = Set(texts.map(\.title))
        var title = g.item.title, n = 2
        while taken.contains(title) { title = "\(g.item.title) (\(arNum(n)))"; n += 1 }
        userTexts.append(TextItem(cat: g.item.cat, title: title, lines: g.item.lines))
        UserTexts.save(userTexts)
        bin = UserTexts.bin().filter { $0.id != g.id }
        UserTexts.setBin(bin)
        account.sync()
        rebuild()
    }

    private func isUser(_ t: TextItem) -> Bool { userTexts.contains { $0.title == t.title } }

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// What the list shows: a search looks through everything, whatever section is chosen.
    private var shown: [ListRow] {
        let q = AR.stripDiacritics(query).trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { return texts.filter { (!inQuran || $0.cat == Self.quran) && AR.stripDiacritics($0.title).contains(q) }.map(ListRow.text) }
        // A juz' repeats surahs, so the ajza' have their own list under the Qur'an.
        let quran = inQuran
        let list = texts.filter { t in t.part == nil ? !(quran && byJuz) : quran && byJuz }
        switch cat {
        case "المفضلة": return favs.compactMap { f in list.first { $0.title == f } }.map(ListRow.text)
        case "نصوصي": return list.filter(isUser).map(ListRow.text)
        case "الكل":
            return sections.filter { $0.name != Self.quran }.flatMap { s -> [ListRow] in
                let r = Sections.rows(s, sub: nil, texts: list.filter { !isUser($0) })
                return r.isEmpty ? [] : [.head(s.name, sub: false)] + r.map { if case .head(let h, _) = $0 { return .head(h, sub: true) }; return $0 }
            }
        default:
            guard let s = section else { return [] }
            return Sections.rows(s, sub: sub, texts: list.filter { !isUser($0) })
        }
    }

    private var todayKind: String? { searching || sub != nil ? nil : cat == "الكل" ? "all" : section?.today }

    private var home: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Logo(size: 38)
                Text(inQuran ? Self.quran : "تسميع").font(Theme.text(32, bold: true))
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)

            let rows = folding(shown)
            let firstText = rows.first { if case .text = $0.row { return true }; return false }?.id
            // The bars stand on a container of its own: on the list itself they were made anew with it, and slid back to their start.
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        if query.isEmpty, cat == "الكل", Config.newer.needed {
                            UpdateCard(url: Config.newer.url).padding(.bottom, 12)
                        }
                        if query.isEmpty, cat == "الكل", let n = notice {
                            NoticeCard(notice: n) { Config.close(n); withAnimation { notice = nil } }.padding(.bottom, 12)
                        }
                        if query.isEmpty, cat == "الكل", let o = occasion { OccasionCard(occasion: o).padding(.bottom, 12) }
                        if let k = todayKind { todayCard(k).id(hijriMode).padding(.bottom, 12).tourTarget("today") }
                        if query.isEmpty { continueCard.padding(.bottom, 12) }
                        if cat == "نصوصي", query.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                if userTexts.isEmpty {
                                    Text("لم تضف نصاً بعد. أضف دعاءً أو نصاً تحفظه وسمّعه كغيره.")
                                        .font(.ui(14.5)).lineSpacing(4).foregroundColor(Theme.sub)
                                }
                                Button { showAdd = true } label: {
                                    Label("أضف نصاً", systemImage: "plus").font(.ui(15, weight: .bold))
                                        .foregroundColor(Theme.bg).frame(maxWidth: .infinity, minHeight: 48)
                                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.ink))
                                }
                                if !userTexts.isEmpty {
                                    Text("اضغط مطوّلاً على نص لاقتراح نشره أو حذفه")
                                        .font(.ui(12.5)).foregroundColor(Theme.sub)
                                }
                                if !bin.isEmpty {
                                    Menu {
                                        ForEach(bin) { g in Button { restore(g) } label: { Label("استعد «\(g.item.title)»", systemImage: "arrow.uturn.backward") } }
                                    } label: {
                                        Label("المحذوفة (\(arNum(bin.count)))", systemImage: "trash").font(.ui(14, weight: .semibold))
                                            .foregroundColor(Theme.teal).frame(minHeight: 44)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20).padding(.bottom, 8)
                        }
                        LazyVStack(spacing: 0) {
                            // A heading can repeat («العامة» under the du'as and the ziyarat).
                            ForEach(rows, id: \.id) { r in
                                switch r.row {
                                case .head(let h, let small): heading(h, small: small)
                                case .group(let g): groupHeading(g, key: r.id)
                                case .text(let t): row(t).tourTarget(r.id == firstText ? "row" : nil)
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        if rows.isEmpty, !(cat == "نصوصي" && query.isEmpty) {
                            Text(cat == "المفضلة" && query.isEmpty ? "اضغط النجمة بجانب أي نص لتجده هنا" : "لا يوجد نص بهذا الاسم")
                                .foregroundColor(Theme.sub).padding(.top, 40)
                        }
                    }
                    .padding(.bottom, 30)
                    .shrinksBar()
                }
                // Another category starts from its top.
                .id(cat + "·" + (sub ?? "") + (byJuz ? "·ج" : ""))
            }
            .floatingTop { topBars }
        }
    }

    /// The search and the sections, floating over the list.
    @ViewBuilder private var topBars: some View {
        GlassSearch(hint: inQuran ? "ابحث عن سورة أو جزء" : "ابحث عن دعاء أو زيارة", text: $query)
        if inQuran { GlassSwitch(options: [(false, "السور"), (true, "الأجزاء")], value: byJuz) { byJuz = $0 } } else { catTabs.tourTarget("chips") }
        if !searching, let s = section, s.subs.count > 1 { subTabs(s) }
    }

    @ViewBuilder private var continueCard: some View {
        if let title = Progress.last, let t = texts.first(where: { $0.title == title }),
           Progress.pos(title) > 0, !Progress.done(title), (t.cat == Self.quran) == inQuran {
            let p = Progress.pos(title), total = max(p, wordCounts[title] ?? p)
            Button { open(t) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Text("أكمل من حيث توقّفت")
                        .font(.ui(13, weight: .semibold))
                        .foregroundColor(Theme.onTealSoft)
                    TitleText(t.title, 24, bold: true).foregroundColor(Theme.onTeal)
                    HStack(spacing: 10) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.12))
                                Capsule().fill(Color(hex: 0x5FC2A6)).frame(width: g.size.width * min(1, Double(p) / Double(total)))
                            }
                        }
                        .frame(height: 5)
                        Text("\(arNum(p)) من \(arNum(total))")
                            .font(.ui(12.5))
                            .foregroundColor(Theme.onTealSoft)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(Theme.tealCard.overlay(Ornament()))
                .clipShape(RoundedRectangle(cornerRadius: 22))
            }
            .padding(.horizontal, 20)
            .padding(.top, 2)
        }
    }

    /// Where the thumb reaches: the test, a new text, the settings. A floating glass bar that
    /// grows small while a list goes down, and whose mark slides to the tab chosen.
    private var bottomBar: some View {
        // Only the bar watches its size: were this whole screen to, every change while a list
        // scrolls would lay the list out again (it stuttered and showed blank).
        BarShell { small in bar(small) }
    }

    private func bar(_ small: Bool) -> some View {
        HStack(spacing: 0) {
            tab(small, "النصوص", "book", on: !inHadith && !inQuran) {
                if !inHadith || inQuran { query = ""; cat = "الكل"; sub = nil }
                inHadith = false
            }
            if sections.contains(where: { $0.name == Self.quran }) {
                tab(small, Self.quran, "book.closed", on: !inHadith && inQuran, tour: "tab.quran") {
                    query = ""; sub = nil; cat = Self.quran
                    inHadith = false
                }
            }
            if Config.on("hadith") {
                tab(small, "الروايات", "quote.bubble", on: inHadith, tour: "tab.hadith") {
                    if inHadith { hadithQuery = ""; hadithCat = "الكل" }
                    inHadith = true
                }
            }
            if Config.on("quiz") { tab(small, "اختبرني", "questionmark.circle", tour: "tab.quiz") { speech.stop(); quiz = QuizStart(hadith: inHadith ? .test : nil, quran: !inHadith && inQuran) } }
            tab(small, "الإعدادات", "gearshape", tour: "tab.settings") { showSettings = true }
        }
        .padding(.horizontal, 6).padding(.vertical, small ? 3 : 6)
        .glass(Capsule())
        .padding(.horizontal, small ? 52 : 12).padding(.bottom, 4)
        .readable()
        .animation(.spring(response: 0.36, dampingFraction: 0.8), value: inHadith ? 2 : inQuran ? 1 : 0)
        .onChange(of: inHadith) { _ in BarState.shared.compact = false }
        .onChange(of: cat) { _ in BarState.shared.compact = false }
    }

    private func tab(_ small: Bool, _ t: String, _ icon: String, on: Bool = false, tour: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: on ? icon + ".fill" : icon).font(.ui(small ? 19 : 21)).frame(height: 26)
                if !small { Text(t).font(.ui(11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8) }
            }
            .foregroundColor(on ? Theme.teal : Theme.soft)
            .frame(maxWidth: .infinity, minHeight: small ? 44 : 50)
            .background {
                if on { Capsule().fill(Theme.teal.opacity(0.14)).matchedGeometryEffect(id: "tab", in: tabMark) }
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel(t)
        .accessibilityAddTraits(on ? .isSelected : [])
        .tourTarget(tour)
    }

    private var catTabs: some View {
        ScrollViewReader { bar in
            GlassTabs {
                ForEach(cats, id: \.self) { c in
                    GlassTab(on: cat == c, bar: catMark) { cat = c } label: {
                        if c == "المفضلة" { Image(systemName: "star.fill").font(.ui(12)) }
                        TitleText(c, 14, ui: .semibold)
                    }
                }
            }
            .onChange(of: cat) { c in sub = nil; withAnimation { bar.scrollTo(c) } }
        }
    }

    /// The sub-sections of a section, smaller than the sections above them.
    private func subTabs(_ s: Sections.Section) -> some View {
        GlassTabs {
            ForEach([nil] + s.subs.map { Optional($0.name) }, id: \.self) { n in
                GlassTab(on: sub == n, bar: subMark, height: 32) { sub = n } label: { Text(n ?? "الكل").font(.ui(13.5, weight: .semibold)) }
            }
        }
    }

    private func heading(_ h: String, small: Bool) -> some View {
        TitleText(h, small ? 15 : 17, ui: .bold)
            .foregroundColor(small ? Theme.sub : Theme.teal)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, small ? 16 : 22)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    /// A Ma'sum's name (or a shrine's city) over his du'as or ziyarat: in gold, larger than the titles under it, with a rule.
    /// Pressing it folds his texts away, or brings them back.
    private func groupHeading(_ g: String, key: String) -> some View {
        let closed = folded.contains(key)
        return Button {
            var s = folded
            if closed { s.remove(key) } else { s.insert(key) }
            withAnimation(.easeInOut(duration: 0.2)) { foldedList = s.sorted().joined(separator: "\n") }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    TitleText(g, 23, bold: true)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down").font(.ui(13, weight: .bold))
                        .rotationEffect(.degrees(closed ? -90 : 0))
                }
                .foregroundColor(Theme.gold)
                Rectangle().fill(Theme.gold.opacity(0.45)).frame(height: 1.2)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .padding(.top, 18)
        .padding(.bottom, 2)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(closed ? "مطويّ" : "مفتوح")
        .accessibilityHint(closed ? "اضغط لإظهار نصوصه" : "اضغط لطيّ نصوصه")
    }

    private var folded: Set<String> { Set(foldedList.split(separator: "\n").map(String.init)) }

    /// The rows with an id each, and without the texts under a folded heading.
    private func folding(_ rows: [ListRow]) -> [(row: ListRow, id: String)] {
        let closed = folded
        var out: [(ListRow, String)] = [], hide = false
        for (i, r) in rows.enumerated() {
            switch r {
            // A heading can repeat («العامة» under the du'as and the ziyarat).
            case .head: hide = false; out.append((r, "h·\(i)"))
            case .group(let g):
                // A Ma'sum has du'as and ziyarat: each folds on its own.
                var key = g
                if i + 1 < rows.count, case .text(let t) = rows[i + 1] { key = t.cat + "·" + g }
                hide = closed.contains(key)
                out.append((r, key))
            case .text(let t): if !hide { out.append((r, "t·" + t.title)) }
            }
        }
        return out
    }

    /// «اليوم الاثنين»: the du'a of the day and of tonight, and the ziyara of the day.
    @ViewBuilder private func todayCard(_ kind: String) -> some View {
        let items = Today.items(kind, texts)
        let amal = Amal.day()
        if !items.isEmpty || !amal.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("اليوم " + Today.names().day)
                    .font(.ui(13, weight: .semibold))
                    .foregroundColor(Theme.teal)
                    .padding(.bottom, 4)
                ForEach(items, id: \.1.title) { label, t in
                    Button { open(t) } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(label).font(.ui(12)).foregroundColor(Theme.sub)
                                TitleText(t.title, 19).foregroundColor(Theme.ink)
                            }
                            Spacer(minLength: 8)
                            if Progress.done(t.title) {
                                Text("تم ✓").font(.ui(12.5, weight: .semibold)).foregroundColor(Theme.teal)
                            } else {
                                Image(systemName: "chevron.left").font(.ui(13, weight: .semibold)).foregroundColor(Theme.faint)
                            }
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    // The text the tour points at, when the list's first one is further down.
                    .tourTarget(t.title == items.first?.1.title ? "row.alt" : nil)
                }
                if !amal.isEmpty && Config.on("amal") {
                    Button { showAmal = true } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(amal.day.text).font(.ui(12)).foregroundColor(Theme.sub)
                                Text(amal.count > 0 ? "أعمال اليوم والليلة" : "أعمال \(Amal.months[amal.day.m - 1])")
                                    .font(Theme.text(19)).foregroundColor(Theme.ink)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.left").font(.ui(13, weight: .semibold)).foregroundColor(Theme.faint)
                        }
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card).overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line)))
            .padding(.horizontal, 20)
            .padding(.top, 2)
        }
    }

    /// Where a juz' begins: «من سورة البقرة ١٤٢».
    private func juzStart(_ t: TextItem) -> String {
        guard let h = t.heads?.first, let m = t.marks?.first else { return "" }
        // The mark keeps the ayah number apart from the word count that follows it.
        return "من \(h) \(arNum(max(m, 1)))\u{200F}"
    }

    private func row(_ t: TextItem) -> some View {
        let total = wordCounts[t.title] ?? 0
        let p = Progress.pos(t.title), done = Progress.done(t.title)
        let fav = favs.contains(t.title)
        return HStack(spacing: 0) {
        Button { open(t) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    TitleText(listTitle(t), 21).foregroundColor(Theme.ink)
                    Text((t.part == nil ? "" : juzStart(t) + " · ") + (total == 0 ? t.cat : searching || cat == "المفضلة" || cat == "نصوصي" ? "\(isUser(t) ? "نصوصي" : t.cat) · \(arNum(total)) كلمة" : "\(arNum(total)) كلمة"))
                        .font(.ui(12.5)).foregroundColor(Theme.sub)
                }
                Spacer(minLength: 8)
                if done {
                    Text("تم ✓").font(.ui(12.5, weight: .semibold)).foregroundColor(Theme.teal)
                } else if p > 0, total > 0 {
                    Text("\(arNum(max(1, p * 100 / total)))٪").font(.ui(12.5, weight: .semibold)).foregroundColor(Theme.tealSoft)
                }
            }
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        Button {
            Favourites.toggle(t.title)
            favs = Favourites.all
            account.sync()
        } label: {
            Image(systemName: fav ? "star.fill" : "star").font(.ui(18))
                .foregroundColor(fav ? Theme.gold : Theme.faint)
                .frame(width: 48, height: 64, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(fav ? "أزل \(t.title) من المفضلة" : "أضف \(t.title) إلى المفضلة")
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .contextMenu {
            if isUser(t) {
                if Report.canOffer(t) { Button { offering = t } label: { Label("اقترح نشره للجميع", systemImage: "paperplane") } }
                Button(role: .destructive) { deleting = t } label: { Label("حذف", systemImage: "trash") }
            }
        }
    }

    /// Under its Ma'sum's heading a title doesn't repeat his name: «دعاؤه في الصباح — الإمام علي عليه السلام».
    private func listTitle(_ t: TextItem) -> String {
        guard let g = t.group, !searching, cat != "المفضلة", t.title.hasSuffix(" — " + g) else { return t.title }
        return String(t.title.dropLast(g.count + 3))
    }

    // MARK: logic

    private func setup() {
        guard texts.isEmpty else { return }
        userTexts = UserTexts.load()
        bin = UserTexts.bin()
        loadCatalog()
        checkCatalog()
        let heard = HeardBy(session)
        heardBy = heard
        speech.onTaskStart = { heard.taskStarted() }
        let main = session, voice = voice
        main.onReset = { voice.clear() }
        // Only a recital is kept, not a test.
        // A test keeps its own recording for each question (HeardBy.voice).
        speech.onOpen = { f in
            let v = heard.session === main ? voice : heard.voice
            heard.recorder = v
            v?.begin(f, heard.session)
            let engine = speech.recognize ? "apple" : !heard.session.quran && ArabicEar.enabled ? "sounds" : "tilawa"
            if heard.session === main { Contribute.shared.begin(f, main, current, engine: engine) }
            #if DEBUG
            TestRecording.shared.begin(f, heard.session, current, engine: engine)
            #endif
            if !speech.recognize, let item = heard.item ?? current, let words = speech.onWords {
                // (A du'a, on trial: heard by the Arabic phoneme model where this build has it.)
                // («حفّظني»: the Qur'an too. Its parts are read from a known word, and are over before Tilawa has
                // found the reader; it then takes them as read, a wrong word with the rest.)
                if item.marks == nil || heard.item != nil, ArabicEar.enabled, ArabicEar.shared.ready {
                    ArabicEar.shared.start(heard.session, atOnce: heard.item != nil, onWords: words, onTaskStart: { heard.taskStarted() })
                } else {
                    TilawaEar.shared.start(heard.session, item, onWords: words, onTaskStart: { heard.taskStarted() })
                }
            }
        }
        speech.onAudio = {
            heard.recorder?.add($0); TilawaEar.shared.push($0); ArabicEar.shared.push($0)
            Contribute.shared.add($0)
            #if DEBUG
            TestRecording.shared.add($0)
            #endif
        }
        speech.onClose = {
            heard.recorder?.note(heard.session); heard.recorder?.end(); heard.recorder = nil
            Contribute.shared.end(main)
            #if DEBUG
            TestRecording.shared.end(heard.session)
            #endif
            TilawaEar.shared.stop()
            ArabicEar.shared.stop()
        }
        // The Qur'an is heard by Tilawa once its model is on the phone (downloaded the first
        // time, while Apple's recogniser hears this reading).
        speech.beforeStart = {
            let ear = TilawaEar.shared
            let quran = (heard.session === main || heard.item != nil) && heard.session.quran && TilawaEar.enabled && (heard.item ?? current).flatMap(TilawaEar.quranRefs) != nil
            let dua = (heard.session === main || heard.item != nil) && !heard.session.quran && TilawaEar.duaEnabled && (heard.item ?? current) != nil
            // (On trial: a du'a is heard by the Arabic phoneme model, not by Tilawa, where it is.)
            if heard.item != nil || heard.session === main && !main.quran && current != nil && current?.marks == nil, ArabicEar.enabled, ArabicEar.shared.ready {
                speech.recognize = false; speech.wantSecond = false
                return
            }
            if quran || dua { ear.prepare(heard.item ?? current) }
            speech.recognize = !((quran || dua) && ear.ready && (heard.item ?? current).flatMap(ear.refs) != nil)
            // (On trial: the second opinion is the Arabic phoneme model's where it is, and Apple isn't run.)
            speech.wantSecond = quran && !speech.recognize && SecondEar.enabled && !(ArabicEar.secondEnabled && ArabicEar.shared.ready)
        }
        // Tilawa still loading (the first time it is downloaded, about 33 MB): listening starts
        // once it is ready, not on Apple's recogniser meanwhile, which then gave way to it unseen.
        speech.waitingFor = {
            let quran = (heard.session === main || heard.item != nil) && heard.session.quran && TilawaEar.enabled && (heard.item ?? current).flatMap(TilawaEar.quranRefs) != nil
            let dua = (heard.session === main || heard.item != nil) && !heard.session.quran && TilawaEar.duaEnabled && (heard.item ?? current) != nil
            guard quran || dua, case .loading(let f) = TilawaEar.shared.state else { return nil }
            return f > 0.01 && f < 0.99 ? "يُنزَّل محرّك التلاوة… \(arNum(Int(f * 100)))٪" : "يُجهَّز محرّك التلاوة…"
        }
        speech.onWords = { words, final in
            let session = heard.session
            // (A word that was none of the text's is shown as «…», not as the mark that stands for it.)
            session.heardNow = words.suffix(8).map { $0 == Session.unheard ? "…" : $0 }.joined(separator: " ")
            heard.feed(words, final: final)
            heard.recorder?.note(session)
            if final {
                LogFile.write("سُمع (نهائي): \(words.joined(separator: " ")) — الموضع \(session.pos)")
                heard.taskStarted()
            }
        }
        speech.onSecond = { words, final in TilawaEar.shared.second(words, final) }
        speech.onSecondTask = { TilawaEar.shared.secondTask() }
        speech.hints = { hintStrings(heard.session) }
        applySettings()
        #if DEBUG
        // `-openText "سورة الشمس" -micFile x.wav`: opens the text from its start and reads the
        // file into it as the microphone, once Tilawa is ready (testing on a device).
        if let t = UserDefaults.standard.string(forKey: "openText"), let item = texts.first(where: { $0.title == t }) {
            TilawaEar.shared.prepare(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                open(item); session.restore(0)
                // `-hafz 1`: «حفّظني» on it instead.
                if UserDefaults.standard.bool(forKey: "hafz") { ArabicEar.shared.prepare(); hafz = item; return }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    while !TilawaEar.shared.ready && TilawaEar.enabled { try? await Task.sleep(nanoseconds: 1_000_000_000) }
                    speech.start()
                }
            }
        }
        #endif
    }

    /// The published list, or the texts the app came with.
    private func loadCatalog() {
        if let s = Catalog.saved() {
            let mine = Set(userTexts.map(\.title))
            for i in s.items { for old in i.old where !mine.contains(old) { Renames.carry(old, to: i.title) } }
            favs = Favourites.all
            // A published list carries no notes: each text takes the ones the app came with, while its lines still match.
            // A list published before a correction (`was`) gives way to the corrected lines.
            let came = Dictionary((Catalog.shipped() ?? []).map { ($0.title, $0) }, uniquingKeysWith: { a, _ in a })
            bundled = s.items.map { e in
                var t = TextItem(cat: e.cat, title: e.title, lines: e.lines)
                if let c = came[e.title] ?? e.old.lazy.compactMap({ came[$0] }).first {
                    if c.was?.contains(Catalog.hash(e.lines.joined(separator: "\n"))) == true {
                        t = TextItem(cat: e.cat, title: e.title, lines: c.lines, notes: c.notes)
                    } else if c.lines.count == e.lines.count { t.notes = c.notes }
                }
                return t
            }
        } else if let arr = Catalog.shipped() {
            // Hidden for now at the owner's request; the texts stay in texts.json.
            let hidden: Set<String> = ["دعاء الجوشن الكبير", "دعاء أبي حمزة الثمالي"]
            bundled = arr.filter { !hidden.contains($0.title) }
        } else {
            speech.status = "ملف texts.json غير موجود في المشروع"
        }
        let have = Set(bundled.map(\.title))
        bundled = Sections.place(bundled + (Catalog.haqiba() + Catalog.sahifa() + Catalog.quran()).filter { !have.contains($0.title) })
        rebuild()
    }

    private func checkCatalog() {
        Task { @MainActor in
            if await Catalog.update() { newList = true; showNewList() }
            if await Hadiths.update() { refresh += 1 }
            if await Config.update() { Config.registerDefaults(); Occasions.applyLook(); if !Config.on("hadith") { inHadith = false }; Hadiths.reload(); notice = Config.notice(); refresh += 1; Notices.schedule(); greet() }
            await Films.fetch()
        }
    }

    private func showNewList() {
        guard newList, !reading, quiz == nil else { return }
        newList = false
        // Opened again from what is saved, which may have come from another phone.
        current = nil; session.words = []
        loadCatalog()
        refresh += 1
        if !inQuran, !cats.contains(cat) { cat = "الكل" }
    }

    /// The list: your own texts first, then the app's (a text of yours hides one of the same name).
    private func rebuild() {
        let mine = Set(userTexts.map(\.title))
        texts = userTexts + bundled.filter { !mine.contains($0.title) }
        // Counting every text's words takes a moment: do it off the main thread so the
        // list answers taps straight away.
        let all = texts
        DispatchQueue.global(qos: .userInitiated).async {
            var counts: [String: Int] = [:]
            for t in all { counts[t.title] = t.lines.reduce(0) { $0 + AR.wordCount($1, quran: t.shown != nil) } }
            DispatchQueue.main.async { wordCounts = counts }
        }
    }

    private func feedWidgets() { WidgetFeed.refresh(texts, own: Set(userTexts.map(\.title))) { wordCounts[$0] ?? 0 } }

    private func open(_ t: TextItem, hadith h: Hadith? = nil) {
        Notices.markOpened(h == nil ? [t.title, "cat:" + t.cat] : ["hadith"])
        speech.stop()
        // From the list beside a text being read: what was got wrong in it is kept, as on leaving it.
        if reading { Progress.recordWeak(session) }
        applySettings()
        hadith = h
        if h != nil {
            // A line or two: always from its beginning.
            current = t
            session.load(t)
        } else if current?.title != t.title || current?.lines != t.lines || session.words.isEmpty {
            current = t
            session.load(t)
            session.restore(Progress.done(t.title) ? 0 : Progress.pos(t.title))
        }
        // Tilawa is loaded as a text opens (a du'a's text with it), to be ready when the reader starts.
        if ArabicEar.enabled && t.marks == nil { ArabicEar.shared.prepare() }
        else if TilawaEar.duaEnabled && t.marks == nil { TilawaEar.shared.prepare(t) }
        else if TilawaEar.enabled && TilawaEar.quranRefs(t) != nil {
            TilawaEar.shared.prepare()
            if SecondEar.enabled && ArabicEar.secondEnabled { ArabicEar.shared.prepare() }
        }
        withAnimation(.easeInOut(duration: 0.25)) { reading = true }
    }

    /// The occasion now on: its card, the look, and its pop-up once.
    private func greet() {
        occasion = Occasions.today()
        Occasions.applyLook()
        // Not over the tour of the first opening.
        guard let o = occasion, UserDefaults.standard.bool(forKey: Tour.homeKey) else { return }
        // Once for each occasion, however often the app is opened during it.
        let key = "\(o.m)-\(o.d)-\(Amal.hijri(Date()).y)"
        if UserDefaults.standard.string(forKey: "occasionPop") != key {
            UserDefaults.standard.set(key, forKey: "occasionPop")
            pop = o
        }
    }

    private func applySettings() {
        speech.useHints = useHints
        speech.onDeviceOnly = onDevice
        session.autoSkip = autoSkip
        session.strict = strict
        if !Voice.on { voice.clear() }
    }

    /// Next words of the expected text, as hints for Apple's recogniser.
    private func hintStrings(_ session: Session) -> [String] {
        let upcoming = session.words.dropFirst(session.pos).prefix(60)
        let plain = upcoming.map { AR.stripDiacritics($0.txt) }
        var out: [String] = []
        var seen = Set<String>()
        for w in plain where !seen.contains(w) { seen.insert(w); out.append(w) }
        var i = 0
        while i + 2 < plain.count && out.count < 100 {
            out.append(plain[i...(i + 2)].joined(separator: " "))
            i += 2
        }
        return Array(out.prefix(100))
    }
}
