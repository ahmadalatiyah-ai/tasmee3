import SwiftUI

/// Where the reader is in learning a text.
struct HafzPlan: Codable, Equatable {
    /// How much a day: so many ayat, or lines of the mushaf.
    var byAyat = true
    var ayat = 5
    var lines = 5
    /// The part today begins at, and the one the day before began at.
    var at = 0
    var before: Int?
    /// The step today's work stopped at.
    var step = 0
    /// The day (`Recall.today`) the last portion was finished.
    var last: Int?
    /// Once the whole text is known: when it is to be recited again.
    var recall: Recall?
    /// How the text was cut when `at` was written: nil before 2026-12-30, 1 before poems went by the verse.
    var cut: Int? = 2
}

/// shortcut: kept on this phone only; add to `Sync` when it should follow the reader's account.
enum HafzStore {
    static func plan(_ title: String) -> HafzPlan? {
        UserDefaults.standard.data(forKey: key(title)).flatMap { try? JSONDecoder().decode(HafzPlan.self, from: $0) }
    }
    static func save(_ title: String, _ p: HafzPlan) { UserDefaults.standard.set(try? JSONEncoder().encode(p), forKey: key(title)) }
    // (2: places are counted in single pieces; the first trial counted them in joined ones.)
    private static func key(_ title: String) -> String { "hafz2." + title }
}

/// «حفّظني»: teaches a text part by part (`Hafz`), or plays it over and over.
struct HafzView: View {
    let item: TextItem
    @ObservedObject var speech: SpeechEngine
    let heardBy: HeardBy
    @Environment(\.dismiss) private var dismiss

    private enum Phase { case loading, setup, step, hearing, done }

    @StateObject private var session = Session()
    @StateObject private var player = QariPlayer()
    @StateObject private var download = QariDownload()
    /// Recordings brought ahead of when they are wanted.
    @State private var ahead: Task<Void, Never>?
    @State private var kept = 0
    @State private var askClear = false
    @State private var phase = Phase.loading
    @State private var words: [Word] = []
    @State private var parts = Hafz.Parts()
    @State private var refs: [(surah: Int, ayah: Int)] = []
    @State private var plan = HafzPlan()
    @State private var steps: [HafzStep] = []
    @State private var at = 0
    /// Which time a part is being heard.
    @State private var time = 1
    /// The setup screen: learning, or only listening.
    @State private var listening = false
    @State private var askRestart = false
    @State private var tries = 0
    /// How often each step went wrong today: one that has twice can be gone past, since the engine may be
    /// the one that is wrong.
    @State private var failed: [Int: Int] = [:]
    /// The words of the step in `session`.
    @State private var span = 0..<0
    @State private var closed = false
    /// The words got wrong today.
    @State private var slips: [Int] = []
    /// The microphone was on when a step ended: the next opens it by itself.
    @State private var keepListening = false
    @State private var times: [String: [[Int]]] = [:]
    @State private var more = false
    /// Only listening: from which line to which.
    @State private var from = 0
    @State private var to = 0
    @State private var hearingLine = 0
    @State private var pass = 1

    @AppStorage("hafzQari") private var qariID = "husary"
    @AppStorage("hafzTimes") private var repeats = 3
    @AppStorage("hafzPasses") private var passes = 1
    @AppStorage("hafzRate") private var rate = 1.0
    @AppStorage("hafzSilence") private var silence = true
    @AppStorage("hafzStretch") private var stretch = 1.0
    @AppStorage(Pref.fontSize) private var fontSize = 27.0
    @AppStorage(Pref.haptics) private var haptics = true
    @AppStorage(Pref.quranFont) private var quranFont = "khatt"

    private var qari: Qari { Qari.all.first { $0.id == qariID } ?? Qari.all[0] }
    private var finished: Bool { !parts.all.isEmpty && plan.at >= parts.all.count }
    private var step: HafzStep? { steps.indices.contains(at) ? steps[at] : nil }

    var body: some View {
        VStack(spacing: 0) {
            switch phase {
            case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            case .setup: setup
            case .step: stepScreen
            case .hearing: hearing
            case .done: ending
            }
        }
        .foregroundColor(Theme.ink)
        .readable()
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear(perform: load)
        .onDisappear { speech.stop(); player.stop(); download.stop(); ahead?.cancel(); heardBy.item = nil }
        .onChange(of: session.pos) { p in if phase == .step, !closed, p >= span.upperBound { close() } }
        .onChange(of: session.errs) { [old = session.errs] new in if new > old { Tone.error(haptics: haptics) } }
        .onChange(of: rate) { player.rate = Float($0) }
        .onChange(of: qariID) { _ in times = qari.times(); download.stop() }
        .onChange(of: download.done) { _ in kept = Qari.kept() }
    }

    // MARK: the plan

    private func load() {
        guard phase == .loading else { return }
        plan = HafzStore.plan(item.title) ?? plan
        times = qari.times()
        kept = Qari.kept()
        refs = TilawaEar.quranRefs(item) ?? []
        let item = item, refs = refs, poem = item.isPoem
        DispatchQueue.global(qos: .userInitiated).async {
            let s = Session()
            s.load(item, quiet: true)
            let w = s.words, none = Set(item.lines.indices.filter { basmala($0) })
            let p = Hafz.parts(w, without: none, verses: poem, ayah: refs.isEmpty ? nil : { $0 < refs.count ? refs[$0] : nil })
            let old = refs.isEmpty && !poem ? p : Hafz.parts(w, without: none)
            DispatchQueue.main.async {
                words = w; parts = p
                if (plan.cut ?? 0) < (poem ? 2 : 1) {
                    plan.at = Hafz.moved(plan.at, from: old, to: p)
                    plan.before = plan.before.map { Hafz.moved($0, from: old, to: p) }
                    if old != p { plan.step = 0 }
                    plan.cut = 2
                    HafzStore.save(item.title, plan)
                }
                plan.at = min(plan.at, p.all.count)
                pickToday()
                phase = .setup
            }
        }
    }

    /// The mushaf writes it before the surah, and it is no numbered ayah of it (al-Fatiha's is).
    private func basmala(_ line: Int) -> Bool { item.marks.map { line < $0.count && $0[line] == 0 } ?? false }

    /// The basmala written before the line these words begin, when they begin it.
    private func opening(_ r: Range<Int>) -> Range<Int>? {
        guard r.lowerBound > 0, case let l = words[r.lowerBound - 1].seg, l != words[r.lowerBound].seg, basmala(l) else { return nil }
        return range(l)
    }

    private var byAyat: Bool { item.isPoem || item.marks != nil && plan.byAyat }
    private func day(_ from: Int) -> Range<Int> {
        byAyat ? Hafz.day(parts, from: from, ayat: plan.ayat) : Hafz.day(parts, from: from, lines: plan.lines)
    }
    private var today: Range<Int> { finished ? 0..<0 : day(plan.at) }

    /// The lines of today's portion, offered first for listening.
    private func pickToday() {
        let d = finished ? parts.all.indices : today
        guard !d.isEmpty else { return }
        from = words[parts.all[d.lowerBound].lowerBound].seg
        to = words[parts.all[d.upperBound - 1].upperBound - 1].seg
    }

    /// Learning from the top again.
    private func restart() {
        plan = HafzPlan(byAyat: plan.byAyat, ayat: plan.ayat, lines: plan.lines)
        HafzStore.save(item.title, plan)
        pickToday()
        begin()
    }

    /// The lines learning or listening can begin at: every one that is taught.
    private var ayat: [Int] { item.lines.indices.filter { !basmala($0) && (!item.isPoem || $0 % 2 == 0) } }
    /// The line a verse begins at; any other text's line is itself.
    private func top(of line: Int) -> Int { item.isPoem ? line - line % 2 : line }

    private var startLine: Binding<Int> {
        Binding(get: { top(of: words[parts.all[min(plan.at, parts.all.count - 1)].lowerBound].seg) },
                set: { l in
                    guard let k = parts.all.firstIndex(where: { words[$0.lowerBound].seg == l }) else { return }
                    // (Somewhere else: what was learnt before it is not today's review.)
                    plan.at = k; plan.step = 0; plan.before = nil
                    HafzStore.save(item.title, plan)
                    pickToday()
                })
    }

    private func begin() {
        if finished {
            steps = Hafz.runs(parts, parts.all.indices).map { HafzStep(kind: .whole, words: $0) }
            plan.step = 0
        } else {
            // (What was learnt earlier the same day needs no going over.)
            let before = plan.last == Recall.today ? nil : plan.before.map { $0..<plan.at }
            steps = Hafz.steps(parts, today, before: before)
        }
        slips = []; failed = [:]
        if !finished, let w = Hafz.runs(parts, today).first { bring(words[w.lowerBound].seg...words[parts.all[today.upperBound - 1].lowerBound].seg) }
        show(min(plan.step, steps.count - 1))
        withAnimation(.easeInOut(duration: 0.2)) { phase = .step }
    }

    /// The recordings of these lines and the basmala.
    private func keys(_ lines: ClosedRange<Int>) -> [String] {
        lines.filter { $0 < refs.count }.map { refs[$0].ayah == 0 ? "001001" : String(format: "%03d%03d", refs[$0].surah, refs[$0].ayah) }
    }

    /// Brings them while the reader is busy with what comes before.
    private func bring(_ lines: ClosedRange<Int>) {
        ahead?.cancel()
        let q = qari, k = keys(lines).filter { !q.has($0) }
        guard !k.isEmpty, !times.isEmpty else { return }
        ahead = Task { _ = await QariDownload.fetch(q, k) }
    }

    // MARK: a step

    private func show(_ i: Int) {
        if i != at || tries == 0 { tries = 0 }
        at = i
        plan.step = i
        HafzStore.save(item.title, plan)
        let s = steps[i]
        reload()
        heardBy.prompt = nil
        heardBy.voice = nil
        heardBy.session = session
        heardBy.item = item
        if s.kind == .listen, clips(s.words) != nil { time = 1; recite() } else if keepListening { speech.start() }
        #if DEBUG
        // `-hafzMic 1`: each step is read by hafz-<step>.wav, put in Documents, as the microphone.
        if UserDefaults.standard.bool(forKey: "hafzMic") { UserDefaults.standard.set("hafz-\(i).wav", forKey: "micFile") }
        LogFile.write("حفّظني: الخطوة \(i) \(s.kind) \(s.words)")
        #endif
    }

    /// The step's words, none of them read yet.
    private func reload() {
        closed = false
        let r = steps[at].words
        session.strict = true
        // (With the basmala written before it: said by the reader, it is something read before the place.)
        session.load(item, segs: Set(words[opening(r)?.lowerBound ?? r.lowerBound].seg...words[r.upperBound - 1].seg))
        let first = session.words.firstIndex { $0.gid >= r.lowerBound } ?? 0
        span = first..<first + r.count
        session.restore(first)
    }

    /// The part in the reciter's voice, then the microphone opens for the reader to say it after them.
    private func recite() {
        guard let s = step, let c = clips(s.words) else { return }
        let i = at
        player.play(c, intro: time == 1 ? opening(s.words).flatMap(clips) ?? [] : [], times: silence ? 1 : repeats, silence: false, rate: Float(rate)) {
            guard phase == .step, at == i else { return }
            if silence { speech.start() } else { go(i + 1) }
        }
    }

    private func clips(_ r: Range<Int>) -> [QariPlayer.Clip]? {
        refs.isEmpty ? nil : QariPlayer.clips(qari, times, words, r, refs)
    }

    /// The last word of the step has been read: judged a moment later, since a word said wrong may be
    /// noticed only then, and takes the reader back to it.
    private func close() {
        closed = true
        let step = at, was = tries
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            guard phase == .step, closed, at == step, tries == was else { return }
            if session.pos < span.upperBound { closed = false } else { judge() }
        }
    }

    private func judge() {
        if steps[at].kind == .listen, time < repeats, clips(steps[at].words) != nil {
            keepListening = true
            speech.stop()
            time += 1
            reload()
            recite()
            return
        }
        keepListening = speech.listening || keepListening
        speech.stop()
        let red = span.filter { session.errAt.contains($0) }
        let unsaid = span.filter { let w = session.words[$0]; return w.revealed || w.state != .shown && !w.opt }
        let wrong = Set(red + unsaid)
        slips += wrong.map { session.words[$0].gid }.filter { !slips.contains($0) }
        // (One red word, said right after, is no reason to say it all again: it may be the engine's slip.)
        let right = unsaid.isEmpty && red.count <= 1 || steps[at].kind == .listen
        if haptics { UINotificationFeedbackGenerator().notificationOccurred(right ? .success : .warning) }
        if !right { tries += 1; failed[at, default: 0] += 1 }
        let next = Hafz.next(steps, at, right: right, tries: tries)
        if next != at { tries = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard phase == .step, closed, session.pos >= span.upperBound else { return }
            go(next)
        }
    }

    private func go(_ i: Int) {
        player.stop()
        guard i < steps.count else { finish(); return }
        show(max(0, i))
    }

    /// «يكفي اليوم»: what was said from memory counts, and tomorrow goes on after it.
    private func enough() {
        let end = Hafz.learnt(parts, today, steps, before: at)
        if end > plan.at { finish(at: end) } else { leave() }
    }

    private func finish(at end: Int? = nil) {
        player.stop()
        speech.stop()
        keepListening = false
        plan.step = 0
        if finished {
            plan.recall = Recall.after(plan.recall, right: slips.isEmpty, today: Recall.today, now: HadithStore.now) ?? plan.recall
        } else {
            // (More learnt the same day: tomorrow all of it is gone over.)
            if plan.last != Recall.today || plan.before == nil { plan.before = plan.at }
            plan.at = end ?? today.upperBound
            plan.last = Recall.today
            if finished {
                plan.recall = Recall.after(nil, right: true, today: Recall.today, now: HadithStore.now)
                Progress.markDone(item.title)
            }
        }
        HafzStore.save(item.title, plan)
        withAnimation(.easeInOut(duration: 0.2)) { phase = .done }
    }

    private func leave() {
        speech.stop(); player.stop()
        keepListening = false
        pickToday()
        withAnimation(.easeInOut(duration: 0.2)) { phase = .setup }
    }

    // MARK: screens

    private func top(_ title: String, back: Bool, enough: Bool = false) -> some View {
        HStack(spacing: 10) {
            Button { if back { leave() } else { dismiss() } } label: {
                Image(systemName: "xmark").font(.ui(15, weight: .semibold)).foregroundColor(Theme.soft)
                    .frame(width: 44, height: 44).background(Circle().fill(Theme.raised))
            }
            .accessibilityLabel(back ? "إيقاف" : "إغلاق")
            Text(title).font(.ui(19, weight: .bold)).lineLimit(1)
            Spacer()
            if enough {
                Button(action: self.enough) {
                    Text("يكفي اليوم").font(.ui(14, weight: .semibold)).foregroundColor(Theme.tealSoft)
                        .padding(.horizontal, 14).frame(minHeight: 44).background(Capsule().fill(Theme.tealBg))
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 10)
    }

    private func row<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t).font(.ui(14, weight: .semibold)).foregroundColor(Theme.sub)
            c()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func big(_ t: String, filled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.ui(16.5, weight: .bold)).foregroundColor(filled ? Theme.onTeal : Theme.soft)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(RoundedRectangle(cornerRadius: 17).fill(filled ? Theme.tealButton : Theme.raised))
        }
    }

    private var sound: Bool { !refs.isEmpty && !today.isEmpty && clips(parts.all[today.lowerBound]) != nil || finished && clips(parts.all[0]) != nil }

    private var progressLine: String {
        if finished {
            let d = (plan.recall?.due ?? 0) - Recall.today
            return d > 0 ? "أتممت حفظها. المراجعة القادمة بعد \(dayCount(d))." : "أتممت حفظها، وحان وقت مراجعتها."
        }
        let n = Hafz.days(parts, from: plan.at, day)
        let each = item.isPoem ? count(plan.ayat, "بيتًا واحدًا", "بيتين", "أبيات", "بيتًا") : byAyat ? count(plan.ayat, "آية واحدة", "آيتين", "آيات", "آية") : count(plan.lines, "سطرًا واحدًا", "سطرين", "أسطر", "سطرًا")
        let left = Set(parts.all[plan.at...].map { top(of: words[$0.lowerBound].seg) }).count
        return (plan.at > 0 && byAyat ? (item.isPoem ? "بقي \(count(left, "بيت واحد", "بيتان", "أبيات", "بيتًا")). " : "بقيت \(count(left, "آية واحدة", "آيتان", "آيات", "آية")). ") : "") + "إذا حفظت \(each) كل يوم تتمّها في \(dayCount(n))."
    }

    private func dayCount(_ n: Int) -> String { count(n, "يوم واحد", "يومين", "أيام", "يومًا") }

    private func count(_ n: Int, _ one: String, _ two: String, _ few: String, _ many: String) -> String {
        n == 1 ? one : n == 2 ? two : "\(arNum(n)) \((3...10).contains(n % 100) ? few : many)"
    }

    private var setup: some View {
        VStack(spacing: 0) {
            top("حفّظني", back: false)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: item.title).font(Theme.text(25, bold: true)).foregroundColor(Theme.onTeal)
                        Text(progressLine).font(.ui(14.5)).foregroundColor(Theme.onTealSoft)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(Theme.tealCard.overlay(Ornament()))
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    if sound {
                        GlassSwitch(options: [(false, "احفظ"), (true, "استمع فقط")], value: listening) { listening = $0 }
                        note(listening ? "القارئ يقرأ ويكرّر، ولا يسمعك التطبيق ولا يحاسبك." : "تسمع القارئ، ثم تردّد والتطبيق يسمعك، ثم يخفي النص شيئًا فشيئًا حتى تحفظه.")
                    }
                    if listening && sound { listenOptions } else { learnOptions }
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
            }
            VStack(spacing: 10) {
                if listening && sound {
                    big("ابدأ الاستماع", filled: true) { hear() }
                } else {
                    big(finished ? "راجعها الآن" : plan.step > 0 ? "أكمل من حيث توقفت" : "ابدأ الحفظ", filled: true, begin)
                    if plan.step > 0 || plan.at > 0 {
                        big("ابدأ من البداية", filled: false) { if plan.at > 0 { askRestart = true } else { restart() } }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .alert("تبدأ من أول النص؟", isPresented: $askRestart) {
            Button("ابدأ من البداية", role: .destructive, action: restart)
            Button("إلغاء", role: .cancel) {}
        } message: { Text("يُمسح ما سُجّل من تقدّمك في حفظ هذا النص.") }
    }

    private func note(_ t: String) -> some View {
        Text(t).font(.ui(14)).foregroundColor(Theme.sub).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var learnOptions: some View {
        if !finished {
            row("ابدأ من") { linePicker(startLine, ayat) }
            row("مقدار اليوم") {
                if item.marks != nil {
                    GlassSwitch(options: [(true, "بالآيات"), (false, "بالأسطر")], value: plan.byAyat) { plan.byAyat = $0; amountChanged() }
                }
                counter(item.isPoem ? "عدد الأبيات" : byAyat ? "عدد الآيات" : "عدد الأسطر", byAyat ? $plan.ayat : $plan.lines)
                    .onChange(of: plan.ayat) { _ in amountChanged() }
                    .onChange(of: plan.lines) { _ in amountChanged() }
                note(todayLine)
            }
        }
        if sound {
            qariRow
            counter("كم مرة تسمع كل جزء وتردّده", $repeats)
            DisclosureGroup(isExpanded: $more) {
                VStack(alignment: .leading, spacing: 18) {
                    rateRow
                    Toggle("أردّد بعد القارئ والتطبيق يسمعني", isOn: $silence).font(.ui(15)).tint(Theme.teal)
                    keepRow
                }
                .padding(.top, 14)
            } label: { Text("خيارات أكثر").font(.ui(15, weight: .semibold)) }
            .tint(Theme.teal)
        }
    }

    @ViewBuilder private var listenOptions: some View {
        row("استمع") {
            HStack(spacing: 10) {
                Text("من").font(.ui(15)); linePicker(Binding(get: { from }, set: { from = $0; to = max(to, $0) }), ayat)
                Text("إلى").font(.ui(15)); linePicker($to, ayat.filter { $0 >= from })
            }
            if let a = ayat.first, let b = ayat.last, from > a || to < b {
                pick(item.part == nil ? "استمع للسورة كاملة" : "استمع للجزء كاملًا") { from = a; to = b }
            }
        }
        qariRow
        counter("كم مرة تتكرر كل آية", $repeats)
        counter("كم مرة تتكرر المجموعة كلها", $passes)
        rateRow
        Toggle("سكتة بعد كل آية لأردّدها مع نفسي", isOn: $silence).font(.ui(15)).tint(Theme.teal)
        if silence {
            row("مدة السكتة") {
                GlassSwitch(options: [(1.0, "عادية"), (2.0, "أطول"), (3.0, "أطول بكثير")], value: stretch) { stretch = $0 }
                note(stretch == 1 ? "بقدر وقت قراءة القارئ." : stretch == 2 ? "ضِعف وقت قراءة القارئ." : "ثلاثة أضعاف وقت قراءة القارئ.")
            }
        }
        keepRow
    }

    private var qariRow: some View {
        row("القارئ") { GlassSwitch(options: Qari.all.map { ($0.id, $0.name) }, value: qariID) { qariID = $0 } }
    }
    /// A number from 1 to 99, by ＋ and −.
    private func counter(_ t: String, _ v: Binding<Int>) -> some View {
        func key(_ icon: String, _ d: Int) -> some View {
            Button { v.wrappedValue = min(99, max(1, v.wrappedValue + d)) } label: {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.tealSoft)
                    .frame(width: 46, height: 44).background(RoundedRectangle(cornerRadius: 13).fill(Theme.tealBg))
            }
            .held()
        }
        return HStack(spacing: 8) {
            Text(t).font(.ui(15)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            key("minus", -1).disabled(v.wrappedValue <= 1)
            Text(arNum(v.wrappedValue)).font(.ui(19, weight: .bold)).frame(minWidth: 38)
            key("plus", 1).disabled(v.wrappedValue >= 99)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t).accessibilityValue(arNum(v.wrappedValue))
        .accessibilityAdjustableAction { v.wrappedValue = min(99, max(1, v.wrappedValue + ($0 == .increment ? 1 : -1))) }
    }

    private func amountChanged() { plan.step = 0; pickToday() }
    private var rateRow: some View {
        row("سرعة القراءة") {
            GlassSwitch(options: [(0.75, "٠٫٧٥"), (1.0, "١"), (1.25, "١٫٢٥"), (1.5, "١٫٥"), (1.75, "١٫٧٥"), (2.0, "٢")], value: rate) { rate = $0 }
        }
    }

    /// The whole surah on the phone, to be heard without a connection; and what the recordings take.
    @ViewBuilder private var keepRow: some View {
        let all = keys(0...item.lines.count - 1), left = all.filter { !qari.has($0) }
        row("صوت القارئ") {
            if download.running {
                HStack(spacing: 12) {
                    ProgressView(value: Double(download.done), total: Double(max(1, download.total))).tint(Theme.teal)
                    Text("\(arNum(download.done)) من \(arNum(download.total))").font(.ui(14)).foregroundColor(Theme.sub)
                    Button("أوقف") { download.stop() }.font(.ui(14, weight: .semibold)).foregroundColor(Theme.tealSoft).frame(minWidth: 44, minHeight: 44)
                }
            } else if left.isEmpty {
                note(item.part == nil ? "السورة محفوظة على جهازك، وتسمعها بلا إنترنت." : "الجزء محفوظ على جهازك، وتسمعه بلا إنترنت.")
            } else {
                let mb = max(1, Int((Double(left.reduce(0) { $0 + (times[$1]?.last?[3] ?? 0) }) / 60_000 * qari.weight).rounded()))
                note(download.failed ? "تعذّر التنزيل. تحقّق من الإنترنت ثم أعد المحاولة." : "يصل من الإنترنت حين تسمعه، ثم يبقى على جهازك.")
                pick((item.part == nil ? "نزّل السورة كاملة" : "نزّل الجزء كاملًا") + " (نحو \(arNum(mb)) ميغابايت)") { download.start(qari, left) }
            }
            if kept > 0, !download.running {
                Button { askClear = true } label: {
                    Text("امسح الأصوات من الجهاز (\(arNum(kept)) ميغابايت)").font(.ui(14)).foregroundColor(Theme.red).frame(minHeight: 44)
                }
            }
        }
        .alert("تمسح أصوات القرّاء من جهازك؟", isPresented: $askClear) {
            Button("امسح", role: .destructive) { ahead?.cancel(); Qari.clear(); kept = Qari.kept() }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("تصل من جديد من الإنترنت حين تسمعها. لا يتأثر حفظك.") }
    }

    private var todayLine: String {
        let d = today
        guard !d.isEmpty else { return "" }
        let a = top(of: words[parts.all[d.lowerBound].lowerBound].seg), b = top(of: words[parts.all[d.upperBound - 1].upperBound - 1].seg)
        return a == b ? "اليوم: \(lineName(a))" : "اليوم: من \(lineName(a)) إلى \(lineName(b))"
    }

    private func linePicker(_ v: Binding<Int>, _ lines: [Int]) -> some View {
        Picker("", selection: v) { ForEach(lines, id: \.self) { Text(item.isPoem ? "\(arNum($0 / 2 + 1)). \(item.lines[$0])" : lineName($0)).lineLimit(1).tag($0) } }
            .pickerStyle(.menu).labelsHidden().tint(Theme.tealSoft)
            .frame(maxWidth: .infinity, minHeight: 44).background(RoundedRectangle(cornerRadius: 13).fill(Theme.tealBg))
    }

    private func pick(_ t: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.ui(14, weight: .semibold)).foregroundColor(Theme.tealSoft)
                .frame(maxWidth: .infinity, minHeight: 44).background(RoundedRectangle(cornerRadius: 13).fill(Theme.tealBg))
        }
    }

    private func lineName(_ i: Int) -> String {
        if item.isPoem { return "البيت \(arNum(i / 2 + 1))" }
        let m = item.marks.flatMap { i < $0.count ? $0[i] : nil } ?? i + 1
        return item.marks == nil ? "السطر \(arNum(m))" : m == 0 ? "البسملة" : "الآية \(arNum(m))"
    }

    private var title: (String, String) {
        guard let s = step else { return ("", "") }
        switch s.kind {
        case .listen:
            guard clips(s.words) != nil else { return ("اقرأها من النص", "اقرأها بصوتك على مهل.") }
            if player.loading { return ("اسمع", "يصل صوت القارئ…") }
            if player.failed { return ("اقرأها من النص", "تعذّر جلب صوت القارئ. تحقّق من الإنترنت، أو اقرأها بصوتك.") }
            if player.playing { return ("اسمع", "المرة \(arNum(silence ? time : player.time)) من \(arNum(repeats))") }
            return ("ردّدها الآن", "أسمعك، والنص أمامك. المرة \(arNum(time)) من \(arNum(repeats)).")
        case .fade: return ("أكمل الناقص", "قلها كاملة، وتذكّر الكلمات المخفية.")
        case .recall: return ("سمّعها من حفظك", "النص مخفي، ويظهر ما تقوله صحيحًا.")
        case .join: return ("اربطها بما قبلها", "قلها مع ما قبلها دون توقف.")
        case .whole: return at == 0 && !finished && steps.count > 1 ? ("راجع ما حفظته في اليوم السابق", "سمّعه كاملًا قبل أن تبدأ الجديد.") : (finished ? "سمّعها كاملة" : "سمّع حفظ اليوم كاملًا", "من حفظك، من أوله إلى آخره.")
        }
    }

    /// Held at a red word, or wrong twice already.
    private var stuck: Bool {
        guard let s = step, s.kind != .listen, !player.playing else { return false }
        return failed[at, default: 0] >= 2 || session.pos < session.words.count && session.words[session.pos].state == .bad
    }

    private var stepScreen: some View {
        let bad = session.pos < session.words.count && session.words[session.pos].state == .bad
        return VStack(spacing: 0) {
            top(item.title, back: true, enough: !finished)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line)
                    Capsule().fill(Theme.teal).frame(width: g.size.width * CGFloat(at) / CGFloat(max(1, steps.count)))
                }
            }
            .frame(height: 6).padding(.horizontal, 16)
            .accessibilityElement().accessibilityLabel("أتممت \(arNum(at)) من \(arNum(steps.count))")

            VStack(alignment: .leading, spacing: 4) {
                Text(title.0).font(.ui(23, weight: .bold))
                Text(tries > 0 && !closed ? "نعيدها مرة أخرى." : title.1).font(.ui(14.5)).foregroundColor(tries > 0 && !closed ? Theme.orange : Theme.sub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.vertical, 16)

            text(session.words[(step.flatMap { opening($0.words) } == nil ? span : 0..<span.upperBound).clamped(to: 0..<session.words.count)], hidden: step.map { Hafz.covered($0, joined: parts.joined) } ?? [], cursor: player.playing ? nil : session.cursor)
                // (Drawn afresh for each step: a word being covered would show through while it fades.)
                .id("\(at)-\(tries)")

            Text(bad ? "خطأ، أعد هذه الكلمة" : player.paused ? "متوقف" : player.playing ? " " : speech.listening ? "أستمع إليك…" : speech.status.isEmpty ? "اضغط الميكروفون وابدأ" : speech.status)
                .font(.ui(14)).foregroundColor(bad ? Theme.red : Theme.sub).padding(.top, 12)
            Text(session.heardNow.isEmpty || player.playing ? " " : "سُمع: " + session.heardNow)
                .font(.ui(13)).foregroundColor(Theme.teal).lineLimit(1).truncationMode(.head).padding(.horizontal, 18).padding(.top, 2)

            HStack {
                if stuck { small("تجاوز") { speech.stop(); tries = 0; go(at + 1) }.disabled(closed) } else { small("السابق") { speech.stop(); tries = 0; go(at - 1) }.disabled(at == 0).opacity(at == 0 ? 0.35 : 1) }
                Spacer()
                if player.playing || player.loading { pauseButton } else { MicButton(speech: speech).disabled(closed) }
                Spacer()
                if let s = step, s.kind != .listen, !player.playing {
                    small("اكشف كلمة") { session.revealWord() }.disabled(closed)
                } else { small("التالي") { speech.stop(); tries = 0; go(at + 1) } }
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10)
        }
    }

    private var pauseButton: some View {
        Button { if player.failed { hear(hearingLine) } else { player.pause() } } label: {
            Group {
                if player.loading { ProgressView().tint(Theme.bg) } else {
                    Image(systemName: player.failed ? "arrow.clockwise" : player.paused ? "play.fill" : "pause.fill").font(.system(size: 26, weight: .semibold)).foregroundColor(Theme.bg)
                }
            }
            .frame(width: 76, height: 76).background(Circle().fill(Theme.teal))
        }
        .disabled(player.loading)
        .accessibilityLabel(player.loading ? "يصل الصوت" : player.failed ? "حاول مرة أخرى" : player.paused ? "أكمل" : "إيقاف مؤقت")
    }

    private func small(_ t: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.ui(14, weight: .semibold))
                .frame(width: 104, height: 46)
                .background(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                .contentShape(Rectangle())
        }
    }

    private func text(_ list: ArraySlice<Word>, hidden: Set<Int>, cursor: Int?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                // (A poem: each half of a verse on its own.)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(item.isPoem ? Array(Set(list.map(\.seg))).sorted() : [-1], id: \.self) { line in
                        FlowLayout(spacing: 7, lineSpacing: 6) {
                            ForEach(list.filter { !$0.glue && (line < 0 || $0.seg == line) }) { w in
                                WordView(word: w, isCursor: w.id == cursor || player.word == w.gid, hint: false, peek: !hidden.contains(w.gid),
                                         size: fontSize + 3, quranFont: quranFont)
                                    .equatable().id(w.id)
                                if let n = ayahEnd(w) { AyahMark(n: n, size: fontSize + 3) }
                            }
                        }
                    }
                }
                .padding(18)
            }
            .onChange(of: cursor) { i in if let i { withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(i) } } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 24).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Theme.line))
        .padding(.horizontal, 16)
    }

    private func ayahEnd(_ w: Word) -> Int? {
        guard let m = item.marks, w.seg < m.count, m[w.seg] > 0 else { return nil }
        var i = w.gid + 1
        while i < words.count, words[i].glue { i += 1 }
        return i == words.count || words[i].seg != w.seg ? m[w.seg] : nil
    }

    // MARK: only listening

    private func hear() {
        pass = 1
        withAnimation(.easeInOut(duration: 0.2)) { phase = .hearing }
        hear(from)
    }

    private func range(_ line: Int) -> Range<Int> {
        let a = words.firstIndex { $0.seg == line } ?? 0
        return a..<(words[a...].firstIndex { $0.seg != line } ?? words.count)
    }

    private func hear(_ line: Int) {
        guard phase == .hearing else { return }
        if line > to {
            guard pass < passes else { leave(); return }
            pass += 1
            hear(from); return
        }
        if basmala(line) { hear(line + 1); return }
        hearingLine = line
        player.stretch = stretch
        guard let c = clips(range(line)) else { leave(); return }
        if line < to { bring(line + 1...min(to, line + 4)) }
        player.play(c, intro: pass == 1 ? opening(range(line)).flatMap(clips) ?? [] : [], times: repeats, silence: silence, rate: Float(rate)) { hear(line + 1) }
    }

    private var hearing: some View {
        VStack(spacing: 0) {
            top(item.title, back: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(lineName(hearingLine)).font(.ui(23, weight: .bold))
                Text(player.loading ? "يصل صوت القارئ…" : player.failed ? "تعذّر جلب الصوت. تحقّق من الإنترنت ثم أعد المحاولة." : (player.paused ? "متوقف" : player.turn ? "سكتة لتردّدها مع نفسك" : "استمع") + " · المرة \(arNum(player.time)) من \(arNum(repeats))" + (passes > 1 ? " · الإعادة \(arNum(pass)) من \(arNum(passes))" : "")).font(.ui(14.5)).foregroundColor(Theme.sub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18).padding(.vertical, 16)
            text(words[(opening(range(hearingLine))?.lowerBound ?? range(hearingLine).lowerBound)..<range(hearingLine).upperBound], hidden: [], cursor: nil)
            HStack {
                small("السابقة") { hear(ayat.last { $0 < hearingLine && $0 >= from } ?? hearingLine) }
                Spacer()
                pauseButton
                Spacer()
                small("التالية") { hear(hearingLine + 1) }
            }
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 10)
        }
    }

    // MARK: the end of the day

    private var ending: some View {
        VStack(spacing: 0) {
            top(item.title, back: false)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(finished ? "أتممت حفظها، ما شاء الله" : "أتممت حفظ اليوم").font(.ui(25, weight: .bold))
                    Text(progressLine).font(.ui(15.5)).foregroundColor(Theme.sub)
                    if !slips.isEmpty {
                        row("كلمات تعثّرت فيها") {
                            FlowLayout(spacing: 10, lineSpacing: 8) {
                                ForEach(slips.sorted().prefix(30), id: \.self) { g in
                                    Text(verbatim: words[g].txt).font(Theme.text(23)).foregroundColor(Theme.red)
                                        .padding(.horizontal, 10).background(RoundedRectangle(cornerRadius: 10).fill(Theme.redBg))
                                }
                            }
                        }
                    }
                    if !finished {
                        Text("غدًا تبدأ بمراجعة ما حفظته اليوم، ثم تنتقل إلى الجديد.").font(.ui(15.5)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
            }
            big("تمّ", filled: true) { dismiss() }.padding(.horizontal, 16).padding(.vertical, 10)
        }
    }
}

private extension View {
    /// Held down, a button goes on counting.
    @ViewBuilder func held() -> some View { if #available(iOS 17.0, *) { buttonRepeatBehavior(.enabled) } else { self } }
}
