import SwiftUI
import UIKit

/// Root: the list of texts, and the reading screen on top of it.
struct ContentView: View {
    @StateObject private var session = Session()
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
    @State private var showSettings = false
    @AppStorage("useHints") private var useHints = true
    @AppStorage("onDevice") private var onDevice = false
    @AppStorage("autoSkip") private var autoSkip = false
    @State private var query = ""
    @State private var cat = "الكل"
    /// Bumped when coming back from reading, so saved progress shows on the list.
    @State private var refresh = 0

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if reading, let t = current {
                ReadingView(session: session, speech: speech, item: t, refresh: refresh,
                            onTest: { quiz = QuizStart(text: t, range: $0) }) {
                    withAnimation(.easeInOut(duration: 0.25)) { reading = false; refresh += 1 }
                }
                .transition(.move(edge: .leading))
            } else {
                home.transition(.move(edge: .trailing))
            }
        }
        .foregroundColor(Theme.ink)
        .onAppear(perform: setup)
        .sheet(isPresented: $showSettings, onDismiss: applySettings) {
            SettingsView(useHints: $useHints, onDevice: $onDevice, autoSkip: $autoSkip, session: session)
        }
        .fullScreenCover(item: $quiz, onDismiss: {
            heardBy?.session = session
            heardBy?.prompt = nil
            refresh += 1
        }) { q in
            if let h = heardBy { QuizView(start: q, texts: texts, speech: speech, heardBy: h) }
        }
        .sheet(isPresented: $showAdd) {
            AddTextView(cats: addCats, taken: Set(texts.map(\.title))) { t in
                userTexts.append(t)
                UserTexts.save(userTexts)
                rebuild()
                cat = "نصوصي"
                open(t)
            }
        }
        .confirmationDialog("تحذف «\(deleting?.title ?? "")»؟", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("حذف", role: .destructive) {
                if let d = deleting {
                    userTexts.removeAll { $0.title == d.title }
                    UserTexts.save(userTexts)
                    Progress.clear(d.title)
                    if current?.title == d.title { current = nil; session.words = [] }
                    rebuild()
                    if userTexts.isEmpty && cat == "نصوصي" { cat = "الكل" }
                }
                deleting = nil
            }
            Button("إلغاء", role: .cancel) { deleting = nil }
        } message: { Text("ما تقدر ترجعه بعد الحذف.") }
    }

    // MARK: home

    private var cats: [String] {
        var seen = ["الكل"]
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
        return texts.filter { t in
            (cat == "الكل" || t.cat == cat || (cat == "نصوصي" && isUser(t))) &&
            (q.isEmpty || AR.stripDiacritics(t.title).contains(q))
        }
    }

    private var home: some View {
        VStack(spacing: 0) {
            HStack {
                Text("تسميع").font(Theme.text(32, bold: true))
                Spacer()
                Button { showAdd = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundColor(Theme.soft)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.raised))
                }
                .accessibilityLabel("أضف نصاً")
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 19))
                        .foregroundColor(Theme.soft)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.raised))
                }
                .accessibilityLabel("الإعدادات")
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(Theme.sub)
                TextField("", text: $query, prompt: Text("ابحث عن دعاء أو زيارة").foregroundColor(Color(hex: 0x5C6866)))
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

            ScrollView {
                VStack(spacing: 0) {
                    if query.isEmpty { continueCard; testRow }
                    catTabs
                    if cat == "نصوصي" {
                        Text("اضغط مطوّلاً على نص عشان تنقله لتصنيف ثاني أو تحذفه")
                            .font(.system(size: 12.5)).foregroundColor(Theme.sub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20).padding(.bottom, 4)
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { t in row(t) }
                    }
                    .padding(.horizontal, 20)
                    if shown.isEmpty {
                        Text("ما فيه نص بهالاسم").foregroundColor(Theme.sub).padding(.top, 40)
                    }
                }
                .padding(.bottom, 30)
                .id(refresh)
            }
        }
    }

    @ViewBuilder private var continueCard: some View {
        if let title = Progress.last, let t = texts.first(where: { $0.title == title }),
           Progress.pos(title) > 0, !Progress.done(title) {
            let p = Progress.pos(title), total = max(p, wordCounts[title] ?? p)
            Button { open(t) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Text("أكمل من حيث وقفت")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Theme.tealSoft)
                    Text(t.title).font(Theme.text(24, bold: true)).foregroundColor(Color(hex: 0xF3F0E8))
                    HStack(spacing: 10) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.12))
                                Capsule().fill(Theme.teal).frame(width: g.size.width * min(1, Double(p) / Double(total)))
                            }
                        }
                        .frame(height: 5)
                        Text("\(arNum(p)) من \(arNum(total))")
                            .font(.system(size: 12.5))
                            .foregroundColor(Color(hex: 0xB8D9CF))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 20).fill(Color(hex: 0x16352F)))
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
        }
    }

    private var testRow: some View {
        Button { speech.stop(); quiz = QuizStart() } label: {
            HStack(spacing: 12) {
                Image(systemName: "list.bullet.rectangle.portrait").font(.system(size: 19)).foregroundColor(Color(hex: 0xE9C46A))
                VStack(alignment: .leading, spacing: 1) {
                    Text("اختبرني").font(.system(size: 15, weight: .bold))
                    Text("أسئلة عشوائية من اللي حفظته").font(.system(size: 12)).foregroundColor(Theme.sub)
                }
                Spacer()
                Image(systemName: "chevron.backward").font(.system(size: 13, weight: .semibold)).foregroundColor(Color(hex: 0x5C6866))
            }
            .padding(.horizontal, 16).frame(minHeight: 58)
            .background(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
            .contentShape(Rectangle())
        }
        .padding(.horizontal, 20).padding(.top, 12)
    }

    private var catTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(cats, id: \.self) { c in
                    Button { cat = c } label: {
                        Text(c)
                            .font(.system(size: 14, weight: .semibold))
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
        .padding(.vertical, 14)
    }

    private func row(_ t: TextItem) -> some View {
        let total = wordCounts[t.title] ?? 0
        let p = Progress.pos(t.title), done = Progress.done(t.title)
        return Button { open(t) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title).font(Theme.text(21)).foregroundColor(Theme.ink).lineLimit(1)
                    Text(total == 0 ? t.cat : cat == "الكل" ? "\(t.cat) · \(arNum(total)) كلمة" : "\(arNum(total)) كلمة")
                        .font(.system(size: 12.5)).foregroundColor(Theme.sub)
                }
                Spacer(minLength: 8)
                if done {
                    Text("تم ✓").font(.system(size: 12.5, weight: .semibold)).foregroundColor(Theme.teal)
                } else if p > 0, total > 0 {
                    Text("\(arNum(max(1, p * 100 / total)))٪").font(.system(size: 12.5, weight: .semibold)).foregroundColor(Theme.tealSoft)
                }
                Image(systemName: "chevron.backward").font(.system(size: 13, weight: .semibold)).foregroundColor(Color(hex: 0x5C6866))
            }
            .frame(minHeight: 64)
            .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0x1C2629)).frame(height: 1) }
            .contentShape(Rectangle())
        }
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
        rebuild()
    }

    // MARK: logic

    private func setup() {
        guard texts.isEmpty else { return }
        if let url = Bundle.main.url(forResource: "texts", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let arr = try? JSONDecoder().decode([TextItem].self, from: data) {
            // Hidden for now at the owner's request; the texts stay in texts.json.
            let hidden: Set<String> = ["دعاء الجوشن الكبير", "دعاء ابي حمزة الثمالي"]
            bundled = arr.filter { !hidden.contains($0.title) }
            userTexts = UserTexts.load()
            rebuild()
        } else {
            speech.status = "ملف texts.json غير موجود في المشروع"
        }
        let heard = HeardBy(session)
        heardBy = heard
        speech.onTaskStart = { heard.taskStarted() }
        speech.onWords = { words, final in
            let session = heard.session
            session.heardNow = words.suffix(8).joined(separator: " ")
            heard.feed(words, final: final)
            if final {
                LogFile.write("سُمع (نهائي): \(words.joined(separator: " ")) — الموضع \(session.pos)")
                heard.taskStarted()
            }
        }
        speech.hints = { hintStrings(heard.session) }
        applySettings()
    }

    /// The list: your own texts first, then the app's.
    private func rebuild() {
        texts = userTexts + bundled
        // Counting every text's words takes a moment: do it off the main thread so the
        // list answers taps straight away.
        let all = texts
        DispatchQueue.global(qos: .userInitiated).async {
            var counts: [String: Int] = [:]
            for t in all { counts[t.title] = t.lines.reduce(0) { $0 + AR.wordCount($1) } }
            DispatchQueue.main.async { wordCounts = counts }
        }
    }

    private func open(_ t: TextItem) {
        speech.stop()
        if current?.title != t.title || session.words.isEmpty {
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
