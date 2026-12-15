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
    @State private var showAdd = false
    @State private var deleting: TextItem?
    @State private var wordCounts: [String: Int] = [:]
    @State private var current: TextItem?
    @State private var heardBy: HeardBy?
    @State private var quiz: QuizStart?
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
    /// Under «القرآن الكريم»: the ajza' rather than the surahs.
    @AppStorage("quranByJuz") private var byJuz = false
    /// Bumped when coming back from reading, so saved progress shows on the list.
    @State private var refresh = 0
    /// A newer list was downloaded while reading; it shows once the reader is back.
    @State private var newList = false
    @ObservedObject private var account = Account.shared
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            // The lists stay underneath while reading, so coming back finds them where they were left.
            VStack(spacing: 0) {
                Group {
                    if inHadith {
                        HadithView(refresh: refresh, query: $hadithQuery, cat: $hadithCat,
                                   onTest: { speech.stop(); quiz = QuizStart(hadith: $0) },
                                   onPlan: { account.sync() }) { open($0.item, hadith: $0) }
                    } else { home }
                }
                .readable()
                bottomBar
            }
            .opacity(reading ? 0 : 1)
            .allowsHitTesting(!reading)
            .accessibilityHidden(reading)
            if reading, let t = current {
                ReadingView(session: session, speech: speech, voice: voice, item: t, hadith: hadith, refresh: refresh,
                            onTest: { quiz = QuizStart(text: t, range: $0) }) {
                    withAnimation(.easeInOut(duration: 0.25)) { reading = false; refresh += 1 }
                }
                .background(Theme.bg.ignoresSafeArea())
                .transition(.move(edge: .leading))
            }
        }
        .foregroundColor(Theme.ink)
        .onAppear(perform: setup)
        .onChange(of: phase) { now in 
            if now == .active { checkCatalog() }
            if now != .inactive { account.sync() }
        }
        .onChange(of: reading) { on in
            if !on { showNewList(); account.sync() }
        }
        .onChange(of: account.arrived) { _ in
            // Your own texts at once, so adding one now can't undo what came.
            userTexts = UserTexts.load()
            favs = Favourites.all
            rebuild()
            newList = true
            showNewList()
        }
        .sheet(isPresented: $showSettings, onDismiss: applySettings) {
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
        .sheet(isPresented: $showAdd) {
            AddTextView(cats: addCats, taken: Set(texts.map(\.title))) { t in
                userTexts.append(t)
                UserTexts.save(userTexts)
                account.sync()
                rebuild()
                cat = "نصوصي"
                inHadith = false
                open(t)
            }
        }
        .confirmationDialog("هل تريد حذف «\(deleting?.title ?? "")»؟", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("حذف", role: .destructive) {
                if let d = deleting {
                    userTexts.removeAll { $0.title == d.title }
                    UserTexts.save(userTexts)
                    Progress.clear(d.title)
                    if favs.contains(d.title) { Favourites.toggle(d.title); favs = Favourites.all }
                    if current?.title == d.title { current = nil; session.words = [] }
                    account.sync()
                    rebuild()
                    if userTexts.isEmpty && cat == "نصوصي" { cat = "الكل" }
                }
                deleting = nil
            }
            Button("إلغاء", role: .cancel) { deleting = nil }
        } message: { Text("لا يمكن استرجاعه بعد الحذف.") }
    }

    // MARK: home

    private var cats: [String] {
        var seen = ["الكل", "المفضلة"]
        if !userTexts.isEmpty { seen.append("نصوصي") }
        for t in texts where !seen.contains(t.cat) { seen.append(t.cat) }
        return seen
    }

    /// Categories offered when adding or moving a text of your own.
    private var addCats: [String] {
        var seen = ["نصوصي"]
        for t in bundled where !seen.contains(t.cat) { seen.append(t.cat) }
        return seen
    }

    private func isUser(_ t: TextItem) -> Bool { userTexts.contains { $0.title == t.title } }

    private var shown: [TextItem] {
        let q = AR.stripDiacritics(query).trimmingCharacters(in: .whitespaces)
        let list = cat == "المفضلة" ? favs.compactMap { f in texts.first { $0.title == f } } : texts
        return list.filter { t in
            // A juz' repeats surahs, so the ajza' have their own list under the Qur'an.
            (t.part == nil ? !(cat == "القرآن الكريم" && byJuz) : cat == "القرآن الكريم" ? byJuz : cat != "الكل" || !q.isEmpty) &&
            (cat == "الكل" || cat == "المفضلة" || t.cat == cat || (cat == "نصوصي" && isUser(t))) &&
            (q.isEmpty || AR.stripDiacritics(t.title).contains(q))
        }
    }

    private var home: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Logo(size: 38)
                Text("تسميع").font(Theme.text(32, bold: true))
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(Theme.sub)
                TextField("", text: $query, prompt: Text("ابحث عن دعاء أو زيارة").foregroundColor(Theme.faint))
                    .foregroundColor(Theme.ink)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(Theme.sub) }
                        .accessibilityLabel("مسح البحث")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .padding(.horizontal, 20)
            .padding(.top, 12)
            catTabs
            if cat == "القرآن الكريم" { quranModes }

            ScrollView {
                VStack(spacing: 0) {
                    if query.isEmpty { continueCard.padding(.bottom, 12) }
                    if cat == "نصوصي" {
                        Text("اضغط مطوّلاً على نص لنقله إلى تصنيف آخر أو حذفه")
                            .font(.system(size: 12.5)).foregroundColor(Theme.sub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20).padding(.bottom, 4)
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { t in row(t) }
                    }
                    .padding(.horizontal, 20)
                    if shown.isEmpty {
                        Text(cat == "المفضلة" && query.isEmpty ? "اضغط النجمة بجانب أي نص لتجده هنا" : "لا يوجد نص بهذا الاسم")
                            .foregroundColor(Theme.sub).padding(.top, 40)
                    }
                }
                .padding(.bottom, 30)
            }
            // Another category starts from its top.
            .id(cat + (byJuz ? "·ج" : ""))
        }
    }

    @ViewBuilder private var continueCard: some View {
        if let title = Progress.last, let t = texts.first(where: { $0.title == title }),
           Progress.pos(title) > 0, !Progress.done(title) {
            let p = Progress.pos(title), total = max(p, wordCounts[title] ?? p)
            Button { open(t) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Text("أكمل من حيث توقّفت")
                        .font(.system(size: 13, weight: .semibold))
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
                            .font(.system(size: 12.5))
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

    /// Where the thumb reaches: the test, a new text, the settings.
    private var bottomBar: some View {
        HStack(spacing: 0) {
            tab("النصوص", "book", on: !inHadith) {
                if !inHadith { query = ""; cat = "الكل" }
                inHadith = false
            }
            tab("الروايات", "quote.bubble", on: inHadith) {
                if inHadith { hadithQuery = ""; hadithCat = "الكل" }
                inHadith = true
            }
            tab("اختبرني", "questionmark.circle") { speech.stop(); quiz = QuizStart(hadith: inHadith ? .test : nil) }
            tab("أضف نصاً", "plus.circle") { showAdd = true }
            tab("الإعدادات", "gearshape") { showSettings = true }
        }
        .padding(.top, 8).padding(.bottom, 2)
        .readable()
        .background(Theme.card.ignoresSafeArea().overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) })
    }

    private func tab(_ t: String, _ icon: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: on ? icon + ".fill" : icon).font(.system(size: 21)).frame(height: 26)
                Text(t).font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundColor(on ? Theme.teal : Theme.sub)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var catTabs: some View {
        ScrollViewReader { bar in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(cats, id: \.self) { c in
                    Button { cat = c } label: {
                        HStack(spacing: 5) {
                            if c == "المفضلة" { Image(systemName: "star.fill").font(.system(size: 12)) }
                            TitleText(c, 14, ui: .semibold)
                        }
                            .foregroundColor(cat == c ? Theme.bg : Theme.soft)
                            .padding(.horizontal, 15)
                            .frame(height: 38)
                            .background(
                                RoundedRectangle(cornerRadius: 19)
                                    .fill(cat == c ? Theme.ink : Theme.card)
                                    .overlay(RoundedRectangle(cornerRadius: 19).stroke(cat == c ? Color.clear : Theme.line))
                            )
                    }
                    .accessibilityAddTraits(cat == c ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
        }
        .onChange(of: cat) { c in withAnimation { bar.scrollTo(c) } }
        }
        .padding(.vertical, 12)
    }

    /// Where a juz' begins: «من سورة البقرة ١٤٢».
    private func juzStart(_ t: TextItem) -> String {
        guard let h = t.heads?.first, let m = t.marks?.first else { return "" }
        // The mark keeps the ayah number apart from the word count that follows it.
        return "من \(h) \(arNum(max(m, 1)))\u{200F}"
    }

    /// السور or الأجزاء, under the Qur'an.
    private var quranModes: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { juz in
                Button { byJuz = juz } label: {
                    Text(juz ? "الأجزاء" : "السور")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(byJuz == juz ? Theme.bg : Theme.soft)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(RoundedRectangle(cornerRadius: 10).fill(byJuz == juz ? Theme.teal : Color.clear))
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(byJuz == juz ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 13).fill(Theme.card))
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
    }

    private func row(_ t: TextItem) -> some View {
        let total = wordCounts[t.title] ?? 0
        let p = Progress.pos(t.title), done = Progress.done(t.title)
        let fav = favs.contains(t.title)
        return HStack(spacing: 0) {
        Button { open(t) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    TitleText(t.title, 21).foregroundColor(Theme.ink)
                    Text((t.part == nil ? "" : juzStart(t) + " · ") + (total == 0 ? t.cat : cat == "الكل" || cat == "المفضلة" ? "\(t.cat) · \(arNum(total)) كلمة" : "\(arNum(total)) كلمة"))
                        .font(.system(size: 12.5)).foregroundColor(Theme.sub)
                }
                Spacer(minLength: 8)
                if done {
                    Text("تم ✓").font(.system(size: 12.5, weight: .semibold)).foregroundColor(Theme.teal)
                } else if p > 0, total > 0 {
                    Text("\(arNum(max(1, p * 100 / total)))٪").font(.system(size: 12.5, weight: .semibold)).foregroundColor(Theme.tealSoft)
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
            Image(systemName: fav ? "star.fill" : "star").font(.system(size: 18))
                .foregroundColor(fav ? Theme.gold : Theme.faint)
                .frame(width: 48, height: 64, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(fav ? "أزل \(t.title) من المفضلة" : "أضف \(t.title) إلى المفضلة")
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .contextMenu {
            if isUser(t) {
                Menu("انقل إلى…") {
                    ForEach(addCats.filter { $0 != t.cat }, id: \.self) { c in
                        Button(c) { move(t, to: c) }
                    }
                }
                Button(role: .destructive) { deleting = t } label: { Label("حذف", systemImage: "trash") }
            }
        }
    }

    private func move(_ t: TextItem, to c: String) {
        guard let i = userTexts.firstIndex(where: { $0.title == t.title }) else { return }
        userTexts[i] = TextItem(cat: c, title: t.title, lines: t.lines)
        UserTexts.save(userTexts)
        account.sync()
        rebuild()
    }

    // MARK: logic

    private func setup() {
        guard texts.isEmpty else { return }
        userTexts = UserTexts.load()
        loadCatalog()
        checkCatalog()
        let heard = HeardBy(session)
        heardBy = heard
        speech.onTaskStart = { heard.taskStarted() }
        let main = session, voice = voice
        main.onReset = { voice.clear() }
        // Only a recital is kept, not a test.
        speech.onOpen = { if heard.session === main { voice.begin($0, main) } }
        speech.onAudio = { voice.add($0) }
        speech.onClose = { voice.note(main); voice.end() }
        speech.onWords = { words, final in
            let session = heard.session
            session.heardNow = words.suffix(8).joined(separator: " ")
            heard.feed(words, final: final)
            if session === main { voice.note(session) }
            if final {
                LogFile.write("سُمع (نهائي): \(words.joined(separator: " ")) — الموضع \(session.pos)")
                heard.taskStarted()
            }
        }
        speech.hints = { hintStrings(heard.session) }
        applySettings()
    }

    /// The published list, or the texts the app came with.
    private func loadCatalog() {
        if let s = Catalog.saved() {
            let mine = Set(userTexts.map(\.title))
            for i in s.items { for old in i.old where !mine.contains(old) { Renames.carry(old, to: i.title) } }
            favs = Favourites.all
            bundled = s.items.map { TextItem(cat: $0.cat, title: $0.title, lines: $0.lines) }
        } else if let arr = Catalog.shipped() {
            // Hidden for now at the owner's request; the texts stay in texts.json.
            let hidden: Set<String> = ["دعاء الجوشن الكبير", "دعاء أبي حمزة الثمالي"]
            bundled = arr.filter { !hidden.contains($0.title) }
        } else {
            speech.status = "ملف texts.json غير موجود في المشروع"
        }
        let have = Set(bundled.map(\.title))
        bundled += (Catalog.haqiba() + Catalog.sahifa() + Catalog.quran()).filter { !have.contains($0.title) }
        rebuild()
    }

    private func checkCatalog() {
        Task { @MainActor in
            if await Catalog.update() { newList = true; showNewList() }
            if await Hadiths.update() { refresh += 1 }
        }
    }

    private func showNewList() {
        guard newList, !reading, quiz == nil else { return }
        newList = false
        // Opened again from what is saved, which may have come from another phone.
        current = nil; session.words = []
        loadCatalog()
        if userTexts.isEmpty, cat == "نصوصي" { cat = "الكل" }
        refresh += 1
        if cat != "نصوصي", !cats.contains(cat) { cat = "الكل" }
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

    private func open(_ t: TextItem, hadith h: Hadith? = nil) {
        speech.stop()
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
        withAnimation(.easeInOut(duration: 0.25)) { reading = true }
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
