import SwiftUI
import UIKit

/// Where the recogniser's words go: the reading on screen, or the test on top of it.
final class HeardBy {
    var session: Session
    /// Set during a test: where the reader's voice is kept for the question on screen.
    var voice: Voice?
    /// The recording the microphone is writing to now.
    var recorder: Voice?
    /// Set during a test: how many words of the question the reader was given.
    var prompt: Int?
    /// The current recognition task began before anything past the opening was read.
    private var fromPrompt = false

    init(_ s: Session) { session = s }

    func taskStarted() {
        session.taskStarted()
        fromPrompt = prompt != nil && session.pos == prompt
    }

    func feed(_ words: [String], final: Bool) {
        let list = fromPrompt ? Quiz.afterPrompt(words, session.words, prompt: prompt ?? 0, final: final) : words
        session.feed(list, final: final)
    }
}

/// What «اختبرني» was opened from.
struct QuizStart: Identifiable {
    let id = UUID()
    /// The text being read, offered as the source; nil when opened from the home list.
    var text: TextItem?
    var range: ClosedRange<Int>?
    /// About the narrations instead of the texts.
    var hadith: HadithTest?
    /// About the Qur'an, opened from its tab.
    var quran = false
}

enum HadithTest {
    /// Questions about what is known.
    case test
    /// Those whose day has come, each recited whole.
    case review
}

/// A result opened to be reviewed, by its place in the list.
private struct ReviewIndex: Identifiable { let i: Int; var id: Int { i } }

/// «اختبرني»: the start of a random passage is shown and the reader goes on from memory.
struct QuizView: View {
    let start: QuizStart
    let texts: [TextItem]
    @ObservedObject var speech: SpeechEngine
    let heardBy: HeardBy
    @Environment(\.dismiss) private var dismiss

    private enum Phase { case setup, asking, result }
    private enum Source: String { case done, one, weak }

    @StateObject private var session = Session()
    @AppStorage("strict") private var strict = false
    @State private var phase = Phase.setup
    @State private var cards: [QuizCard] = []
    @State private var at = 0
    @State private var results: [QuizResult] = []
    /// The question on screen has been answered; its words stay up until «التالي».
    @State private var answered = false
    /// The microphone was on when the question ended: the next one starts listening by itself.
    @State private var keepListening = false
    @State private var ready = false
    @State private var source = Source.one
    @State private var text: TextItem?
    @State private var range: ClosedRange<Int>?
    @State private var doneTexts: [TextItem] = []
    @State private var weakPools: [QuizPool] = []
    @State private var picking = false
    @State private var leaving = false
    @State private var making = false
    @State private var nothing = false
    /// The Qur'an: what to ask from — "now" (what is being read), "done" (all that was completed) or "picked".
    @State private var scope = "done"
    @AppStorage("quizScope") private var savedScope = "done"
    /// The surahs and ajza' chosen, a title on each line.
    @AppStorage("quizSurahs") private var surahList = ""
    @State private var pickingSurahs = false
    @State private var quranDone: [TextItem] = []
    @AppStorage("quizCount") private var count = 10
    @AppStorage("quizLength") private var length = 1
    @AppStorage("quizAsks") private var asks = 7
    /// The name picked for «من القائل؟».
    @State private var picked: String?
    /// The question's recording; and a result opened to be reviewed.
    @State private var cardVoice: Voice?
    @State private var reviewing: Int?
    @AppStorage(Pref.fontSize) private var fontSize = 27.0
    @AppStorage(Pref.tashkeel) private var tashkeel = true
    @AppStorage(Pref.haptics) private var haptics = true

    var body: some View {
        VStack(spacing: 0) {
            switch phase {
            case .setup: setup
            case .asking: asking
            case .result: result
            }
        }
        .foregroundColor(Theme.ink)
        .readable()
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .onAppear(perform: prepare)
        .onDisappear {
            speech.stop()
            heardBy.voice = nil
            for r in results { r.voice?.clear() }
        }
        .onChange(of: session.finished) { f in if f && phase == .asking { answer(skipped: false) } }
        .sheet(item: Binding(get: { reviewing.map(ReviewIndex.init) }, set: { reviewing = $0?.i })) { x in
            let r = results[x.i]
            if let s = r.review, let v = r.voice {
                ResultView(session: s, voice: v, title: r.card.hadith?.hadith.title ?? r.card.item.title,
                           onListen: { speech.stop() },
                           onForgive: {
                               // «قرأتها صحيحة»: the answer is counted again without that mistake.
                               results[x.i].mistakes = s.words.filter { !$0.opt && !$0.prior && ($0.revealed || s.errAt.contains($0.id)) }.count
                           },
                           onReview: { _ in }, onAgain: {}, onOther: {}, actions: false)
            }
        }
        .onChange(of: session.errs) { [old = session.errs] new in
            if new > old { Tone.error(haptics: haptics) }
        }
        .sheet(isPresented: $picking) {
            TextPicker(texts: plain, selected: text?.title) { t in
                if t.title != text?.title { range = nil }
                text = t; source = .one
            }
        }
        .confirmationDialog("هل تريد إنهاء الاختبار؟", isPresented: $leaving, titleVisibility: .visible) {
            if !results.isEmpty { Button("عرض نتيجتي") { speech.stop(); withAnimation { phase = .result } } }
            Button("إنهاء الاختبار", role: .destructive) { dismiss() }
            Button("متابعة الاختبار", role: .cancel) {}
        }
    }

    // MARK: setup

    private func prepare() {
        guard !ready else { return }
        ready = true
        if start.hadith == .review {
            begin(HadithStore.due.prefix(20).map { HadithQuiz.card($0, .whole, all: Hadiths.all) })
            return
        }
        if start.hadith != nil { return }
        if quran {
            text = start.text; range = start.range
            quranDone = texts.filter { $0.shown != nil && Progress.done($0.title) }
            // (An older choice, such as one juz', falls back to these two.)
            scope = start.text != nil ? "now" : savedScope == "picked" || quranDone.isEmpty ? "picked" : "done"
            return
        }
        doneTexts = plain.filter { Progress.done($0.title) }
        if let t = start.text {
            text = t; range = start.range; source = .one
        } else {
            text = plain.first { $0.title == Progress.last } ?? plain.first
            source = doneTexts.isEmpty ? .one : .done
        }
        findWeak()
    }

    private func findWeak() {
        let hard = plain.map { ($0, Progress.weak($0.title).union(Progress.chronic($0.title))) }.filter { !$0.1.isEmpty }
        DispatchQueue.global(qos: .userInitiated).async {
            let pools = hard.map { t, words -> QuizPool in
                var p = QuizPool(item: t, starts: Quiz.segments(of: t, holding: words))
                p.first = Set(Quiz.segments(of: t, holding: Progress.chronic(t.title)))
                return p
            }.filter { !$0.starts.isEmpty }
            DispatchQueue.main.async {
                weakPools = pools
                if pools.isEmpty && source == .weak { source = .one }
            }
        }
    }

    /// The Qur'an has a test of its own: from its tab, or from a surah or juz' being read.
    private var quran: Bool { start.hadith == nil && (start.quran || start.text?.shown != nil) }
    /// The texts the other test asks from: everything but the Qur'an.
    private var plain: [TextItem] { texts.filter { $0.shown == nil } }
    private var surahs: [TextItem] { texts.filter { $0.shown != nil && $0.part == nil } }
    private var ajza: [TextItem] { texts.filter { $0.part != nil } }
    private var chosen: Set<String> { Set(surahList.split(separator: "\n").map(String.init)) }

    private func pools() -> [QuizPool] {
        if quran {
            switch scope {
            case "now": return text.map { [QuizPool(item: $0, range: range)] } ?? []
            case "done": return quranDone.map { QuizPool(item: $0) }
            default: let c = chosen; return (ajza + surahs).filter { c.contains($0.title) }.map { QuizPool(item: $0) }
            }
        }
        switch source {
        case .done: return doneTexts.map { QuizPool(item: $0) }
        case .one: return text.map { [QuizPool(item: $0, range: range)] } ?? []
        case .weak: return weakPools
        }
    }

    private func begin() {
        if start.hadith != nil {
            let c = HadithQuiz.make(HadithStore.known, all: Hadiths.all, count: count, asks: asks)
            if !c.isEmpty { begin(c) }
            return
        }
        let p = pools(), n = count, l = length, q = quran
        if q, scope != "now" { savedScope = scope }
        making = true; nothing = false
        DispatchQueue.global(qos: .userInitiated).async {
            let c = q ? Quiz.makeQuran(p, count: n, length: l) : Quiz.make(p, count: n, length: l)
            DispatchQueue.main.async {
                making = false
                if c.isEmpty { nothing = true } else { begin(c) }
            }
        }
    }

    private func begin(_ c: [QuizCard]) {
        cards = c; results = []
        show(0)
        withAnimation(.easeInOut(duration: 0.2)) { phase = .asking }
    }

    private var canBegin: Bool {
        if start.hadith != nil { return asks != 0 && !HadithStore.known.isEmpty }
        return !making && !pools().isEmpty
    }

    private var weakCount: Int { weakPools.reduce(0) { $0 + $1.starts.count } }

    private var textLabel: String {
        guard let t = text else { return "" }
        guard let r = range else { return t.title }
        return r.count == 1 ? "\(t.title) · مقطع \(arNum(r.lowerBound + 1))"
            : "\(t.title) · مقاطع \(arNum(r.lowerBound + 1))–\(arNum(r.upperBound + 1))"
    }

    private var setup: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                roundButton("xmark", "إغلاق") { dismiss() }
                Text(quran ? "اختبرني · القرآن الكريم" : "اختبرني").font(.system(size: 22, weight: .bold))
                Spacer()
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("كيف يعمل؟").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.onTealSoft)
                        Text(start.hadith != nil ? "أسئلة عن الروايات التي حفظتها. الرواية التي تخطئ فيها تعود إليك أكثر من غيرها." : quran ? "تظهر لك آية، وتكمل من حفظك الآية التي بعدها. اختبر نفسك في كل ما أتممته، أو اختر السور والأجزاء التي تريد." : "تظهر لك بداية مقطع من موضع عشوائي، وتكمل أنت الباقي من حفظك. كل كلمة تكشفها تُحسب خطأً.")
                            .font(.system(size: 14.5)).lineSpacing(5).foregroundColor(Theme.onTeal)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(Theme.tealCard.overlay(Ornament()))
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    if start.hadith != nil { hadithSetup } else if quran { quranSetup } else {
                    section("مصدر الأسئلة") {
                        VStack(spacing: 8) {
                            sourceRow(.one, "نص واحد", textLabel, enabled: text != nil) {
                                Button { picking = true } label: {
                                    Text("تغيير").font(.system(size: 13.5, weight: .semibold)).foregroundColor(Theme.tealSoft)
                                        .padding(.horizontal, 12).frame(height: 44)
                                }
                                .accessibilityLabel("تغيير النص")
                            }
                            sourceRow(.done, "كل ما أتممته",
                                      doneTexts.isEmpty ? "لم تُتمّ أي نص حتى الآن" : "النصوص التي عليها «تم» · \(arNum(doneTexts.count))",
                                      enabled: !doneTexts.isEmpty) { EmptyView() }
                            sourceRow(.weak, "مقاطعي الضعيفة",
                                      weakCount == 0 ? "ليست لديك مقاطع ضعيفة" : "ما أخطأت فيه من قبل · \(arNum(weakCount))",
                                      enabled: weakCount > 0) { EmptyView() }
                        }
                    }
                    section("عدد الأسئلة") {
                        segments([5, 10, 15, 20].map { ($0, arNum($0)) }, $count)
                    }
                    section("طول كل سؤال") {
                        segments([(1, "مقطع"), (2, "مقطعان"), (3, "٣ مقاطع")], $length)
                    }
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
            }

            VStack(spacing: 8) {
                if nothing {
                    Text(quran ? "الآيات هنا لا تكفي لسؤال. اختر نطاقاً أكبر." : "المقاطع هنا قصيرة ولا تكفي لسؤال. اختر نصاً أو نطاقاً أكبر.")
                        .font(.system(size: 13)).foregroundColor(Theme.orange)
                }
                Button { begin() } label: { filled("ابدأ الاختبار") }
                    .disabled(!canBegin)
                    .opacity(canBegin ? 1 : 0.5)
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 12)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
    }

    private var quranSetup: some View {
        let picked = chosen.count, done = quranDone.count
        return VStack(alignment: .leading, spacing: 20) {
            section("نطاق الاختبار") {
                VStack(spacing: 8) {
                    if start.text != nil { scopeRow("now", "ما أقرؤه الآن", textLabel) { EmptyView() } }
                    scopeRow("done", "كل ما أتممته", done == 0 ? "لم تُتمّ سورة أو جزءاً حتى الآن" : "السور والأجزاء التي عليها «تم» · \(arNum(done))") { EmptyView() }
                        .disabled(done == 0).opacity(done == 0 ? 0.5 : 1)
                    scopeRow("picked", "سور وأجزاء أختارها", picked == 0 ? "لم تختر شيئاً بعد" : "المختار: \(arNum(picked))") {
                        Button { pickingSurahs = true } label: {
                            Text("اختيار").font(.system(size: 13.5, weight: .semibold)).foregroundColor(Theme.tealSoft)
                                .padding(.horizontal, 12).frame(height: 44)
                        }
                        .accessibilityLabel("اختيار السور والأجزاء")
                    }
                }
            }
            section("عدد الأسئلة") {
                segments([5, 10, 15, 20].map { ($0, arNum($0)) }, $count)
            }
            section("طول كل سؤال") {
                segments([(1, "آية"), (2, "آيتان"), (3, "٣ آيات")], $length)
            }
        }
        .sheet(isPresented: $pickingSurahs) {
            SurahPicker(ajza: ajza.map(\.title), surahs: surahs.map(\.title), chosen: chosen) { surahList = $0.joined(separator: "\n"); scope = "picked"; nothing = false }
        }
    }

    private func scopeRow<T: View>(_ s: String, _ title: String, _ sub: String, @ViewBuilder trailing: () -> T) -> some View {
        let on = scope == s
        return HStack(spacing: 4) {
            Button { if s == "picked", chosen.isEmpty { pickingSurahs = true } else { scope = s; nothing = false } } label: {
                HStack(spacing: 12) {
                    Circle().strokeBorder(on ? Theme.teal : Theme.faint, lineWidth: on ? 6 : 2)
                        .frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 15, weight: .semibold))
                        Text(sub).font(.system(size: 12.5)).foregroundColor(Theme.sub).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(on ? .isSelected : [])
            trailing()
        }
        .padding(.leading, 14).padding(.trailing, 4)
        .frame(minHeight: 64)
        .background(RoundedRectangle(cornerRadius: 16).fill(on ? Theme.tealBg : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Theme.teal : Theme.line, lineWidth: on ? 1.5 : 1))
    }

    private var hadithSetup: some View {
        let known = HadithStore.known.count
        return VStack(alignment: .leading, spacing: 20) {
            if known == 0 {
                Text("لم تحفظ أي رواية حتى الآن. سمّع رواية من حفظك أولاً، ثم اختبر نفسك فيها.")
                    .font(.system(size: 14.5)).lineSpacing(5).foregroundColor(Theme.orange)
            } else {
                Text("الروايات التي حفظتها: \(arNum(known))").font(.system(size: 14.5, weight: .semibold))
            }
            section("نوع الأسئلة") {
                VStack(spacing: 8) {
                    ask(.rest, "تظهر بدايتها، وتكملها بصوتك")
                    ask(.whole, "يظهر موضوعها وقائلها، وتقولها كاملة")
                    ask(.who, "تظهر الرواية، وتختار قائلها")
                }
            }
            section("عدد الأسئلة") {
                segments([5, 10, 15, 20].map { ($0, arNum($0)) }, $count)
                if known > 0, known < count {
                    Text("لكل رواية سؤال واحد، فسيكون عدد الأسئلة \(arNum(known)).").font(.system(size: 12.5)).foregroundColor(Theme.sub)
                }
            }
        }
    }

    private func ask(_ a: HadithAsk, _ sub: String) -> some View {
        let on = asks & a.rawValue != 0
        return Button { asks ^= a.rawValue } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 21)).foregroundColor(on ? Theme.teal : Theme.faint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.name).font(.system(size: 15, weight: .semibold))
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

    private func sourceRow<T: View>(_ s: Source, _ title: String, _ sub: String, enabled: Bool,
                                    @ViewBuilder trailing: () -> T) -> some View {
        let on = source == s
        return HStack(spacing: 4) {
            Button { source = s; nothing = false } label: {
                HStack(spacing: 12) {
                    Circle().strokeBorder(on ? Theme.teal : Theme.faint, lineWidth: on ? 6 : 2)
                        .frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 15, weight: .semibold))
                        Text(sub).font(.system(size: 12.5)).foregroundColor(Theme.sub).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(on ? .isSelected : [])
            trailing()
        }
        .padding(.leading, 14).padding(.trailing, 4)
        .frame(minHeight: 64)
        .background(RoundedRectangle(cornerRadius: 16).fill(on ? Theme.tealBg : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Theme.teal : Theme.line, lineWidth: on ? 1.5 : 1))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }

    private func segments(_ options: [(Int, String)], _ value: Binding<Int>) -> some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.0) { v, label in
                let on = value.wrappedValue == v
                Button { value.wrappedValue = v; nothing = false } label: {
                    Text(label).font(.system(size: 14, weight: .semibold))
                        .foregroundColor(on ? Theme.bg : Theme.soft)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(RoundedRectangle(cornerRadius: 11).fill(on ? Theme.ink : Color.clear))
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub)
            content()
        }
    }

    // MARK: questions

    private func show(_ i: Int) {
        let c = cards[i]
        at = i
        answered = false
        picked = nil
        session.strict = strict
        session.load(c.item, segs: Set(c.segs))
        session.restore(c.prompt)
        heardBy.prompt = c.prompt > 0 ? c.prompt : nil
        heardBy.session = session
        let v = Voice(folder: "quiz-\(i)")
        cardVoice = v
        heardBy.voice = Voice.on ? v : nil
    }

    private func answer(skipped: Bool) {
        guard !answered else { return }
        answered = true
        if asksWho {
            results.append(QuizResult(card: cards[at], session: session, skipped: true))
            return
        }
        keepListening = speech.listening
        speech.stop()
        var r = QuizResult(card: cards[at], session: session, skipped: skipped)
        if !r.ok, !skipped { r.review = session.snapshot(); r.voice = cardVoice }
        results.append(r)
        // A skipped question counts as weak at the word the reader was stuck on.
        Progress.recordWeak(session, stuck: skipped, covered: true)
        if let q = cards[at].hadith, !r.ok || q.ask == .whole { HadithStore.recited(q.hadith.title, right: r.ok) }
        if haptics && r.ok { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }

    /// The question on screen is answered by picking a name, not by reciting.
    private var asksWho: Bool { cards[at].hadith?.ask == .who }

    private func pick(_ name: String) {
        guard !answered, let q = cards[at].hadith else { return }
        answered = true
        picked = name
        let r = QuizResult(card: cards[at], right: name == q.hadith.by)
        results.append(r)
        if haptics { UINotificationFeedbackGenerator().notificationOccurred(r.ok ? .success : .error) }
    }

    private func next() {
        if !answered { answer(skipped: true) }
        guard at + 1 < cards.count else {
            withAnimation(.easeInOut(duration: 0.2)) { phase = .result }
            return
        }
        show(at + 1)
        if keepListening && !asksWho { speech.start() }
    }

    private var asking: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    roundButton("xmark", "إنهاء الاختبار") { leaving = true }
                    Text("سؤال \(arNum(at + 1)) من \(arNum(cards.count))").font(.system(size: 18, weight: .bold))
                    Spacer()
                    Text("صحيح: \(arNum(results.filter(\.ok).count))")
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.tealSoft)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.tealBg))
                }
                HStack(spacing: 4) {
                    ForEach(cards.indices, id: \.self) { i in
                        Capsule()
                            .fill(i < results.count ? (results[i].ok ? Theme.teal : Theme.orange) : i == at ? Theme.ink : Theme.line)
                            .frame(height: 6)
                    }
                }
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 10)

            card.padding(.horizontal, 16).padding(.top, 4)

            Text(session.heardNow.isEmpty || answered ? " " : "سُمع: " + session.heardNow)
                .font(.system(size: 12)).foregroundColor(Theme.tealSoft.opacity(0.8))
                .lineLimit(1).truncationMode(.head)
                .padding(.horizontal, 16).padding(.top, 10)

            HStack {
                sideButton("اكشف كلمة", color: Theme.orange, border: Theme.orange.opacity(0.4)) { session.revealWord() }
                    .disabled(answered || asksWho).opacity(asksWho ? 0 : answered ? 0.35 : 1)
                Spacer()
                MicButton(speech: speech).disabled(answered || asksWho).opacity(asksWho ? 0 : answered ? 0.35 : 1)
                Spacer()
                if answered {
                    Button { next() } label: {
                        Text(at + 1 < cards.count ? "التالي" : "النتيجة").font(.system(size: 15, weight: .bold))
                            .foregroundColor(Theme.bg)
                            .frame(width: 104, height: 46)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.ink))
                    }
                } else {
                    sideButton("تخطّي", color: Theme.ink, border: Theme.line) { next() }
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 10)
        }
    }

    private var card: some View {
        let c = cards[at]
        return VStack(alignment: .leading, spacing: 12) {
            if let q = c.hadith {
                Text(q.ask.name).font(.system(size: 12.5)).foregroundColor(Theme.sub)
                if q.ask != .who {
                    Text(verbatim: c.item.title).font(Theme.text(23, bold: true))
                    Text(verbatim: q.hadith.by).font(.system(size: 13.5, weight: .semibold)).foregroundColor(Theme.teal)
                }
            } else {
                Text(c.label ?? "\(c.item.title) · مقطع \(arNum(c.segs.lowerBound + 1))")
                    .font(.system(size: 12.5)).foregroundColor(Theme.sub).lineLimit(1)
            }
            if let q = c.hadith, q.ask == .who { who(q) } else {
            ScrollViewReader { proxy in
                ScrollView {
                    FlowLayout(spacing: 7, lineSpacing: 2) {
                        // (A word drawn with the one before it, as the letters opening a surah, is not drawn again.)
                        ForEach(session.words.filter { !$0.glue }) { w in
                            WordView(word: w, isCursor: !answered && w.id == session.cursor, hint: false, peek: false,
                                     size: fontSize, tashkeel: tashkeel, tint: tint(w))
                                .equatable()
                                .id(w.id)
                            if let n = ayahEnd(w, in: c.item) { AyahMark(n: n, size: fontSize) }
                        }
                    }
                    .id(c.id)
                }
                .onChange(of: session.cursor) { i in
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(i) }
                }
            }
            }
            Text(note.0).font(.system(size: 13.5)).foregroundColor(note.1)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 24).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Theme.line))
    }

    /// The Qur'an: the number of the ayah that ends at this word.
    private func ayahEnd(_ w: Word, in item: TextItem) -> Int? {
        guard let marks = item.marks, w.seg < marks.count, marks[w.seg] > 0 else { return nil }
        guard let last = session.words.last(where: { $0.seg == w.seg && !$0.glue }), last.id == w.id else { return nil }
        return marks[w.seg]
    }

    private func who(_ q: HadithQuestion) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: tashkeel ? q.hadith.text : AR.stripDiacritics(q.hadith.text))
                    .font(Theme.text(fontSize)).lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 10)
                ForEach(q.names, id: \.self) { n in
                    let right = answered && n == q.hadith.by, wrong = answered && n == picked && !right
                    Button { pick(n) } label: {
                        HStack {
                            Text(n).font(.system(size: 15.5, weight: .semibold))
                            Spacer()
                            if right { Image(systemName: "checkmark") } else if wrong { Image(systemName: "xmark") }
                        }
                        .foregroundColor(right ? Theme.teal : wrong ? Theme.red : Theme.ink)
                        .padding(.horizontal, 14).frame(minHeight: 50)
                        .background(RoundedRectangle(cornerRadius: 14).fill(right ? Theme.tealBg : wrong ? Theme.redBg : Theme.raised))
                        .contentShape(Rectangle())
                    }
                    .disabled(answered)
                    .accessibilityLabel(right ? n + "، الإجابة الصحيحة" : wrong ? n + "، إجابتك خطأ" : n)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func tint(_ w: Word) -> Color? {
        if w.prior { return Theme.tealSoft }
        if session.errAt.contains(w.id) && answered { return Theme.red }
        if w.revealed { return Theme.weakInk }
        return nil
    }

    private var note: (String, Color) {
        if asksWho {
            guard answered else { return ("اختر اسم القائل", Theme.sub) }
            return results.last?.ok == true ? ("إجابة صحيحة", Theme.teal) : ("الإجابة الصحيحة باللون الأخضر", Theme.red)
        }
        if answered, let r = results.last {
            if r.mistakes > 0 {
                return (r.mistakes == 1 ? "خطأ واحد في هذا السؤال" : "الأخطاء في هذا السؤال: \(arNum(r.mistakes))", Theme.red)
            }
            if r.missed > 0 { return ("كلمات لم تُسمع جيداً: \(arNum(r.missed)) (بالبرتقالي)", Theme.orange) }
            return ("ممتاز، بلا أي خطأ", Theme.teal)
        }
        if session.pos < session.words.count, session.words[session.pos].state == .bad {
            return ("خطأ، أعد الكلمة أو اضغط «اكشف كلمة»", Theme.red)
        }
        if !speech.listening {
            return (speech.status.isEmpty ? "اضغط الميكروفون و" + (whole ? "قلها من حفظك" : "أكمل من حفظك") : speech.status, Theme.sub)
        }
        return (whole ? "قلها من حفظك…" : "أكمل من حفظك…", Theme.sub)
    }

    private var whole: Bool { cards[at].hadith?.ask == .whole }

    // MARK: result

    private var wrong: [QuizResult] { results.filter { !$0.ok } }

    private var result: some View {
        let good = results.count - wrong.count
        return VStack(spacing: 18) {
            HStack(spacing: 10) {
                roundButton("xmark", "إغلاق") { dismiss() }
                Text(start.hadith == .review ? "نتيجة المراجعة" : "نتيجة الاختبار").font(.system(size: 18, weight: .bold))
                Spacer()
            }
            VStack(spacing: 4) {
                Text("\(arNum(good)) من \(arNum(results.count))").font(.system(size: 46, weight: .bold)).foregroundColor(Theme.teal)
                Text(wrong.isEmpty ? "ما شاء الله، بلا أي خطأ" : good * 10 >= results.count * 7 ? "أحسنت" : "تحتاج إلى مراجعة")
                    .font(Theme.text(24, bold: true))
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { i, r in
                        if r.review != nil {
                            Button { speech.stop(); reviewing = i } label: { resultRow(r) }.buttonStyle(.plain)
                        } else { resultRow(r) }
                    }
                }
            }
            HStack(spacing: 10) {
                if !wrong.isEmpty {
                    Button { begin(wrong.map(\.card).shuffled()) } label: { filled("درّبني على الأخطاء") }
                }
                Button {
                    if start.hadith == .review { dismiss(); return }
                    findWeak()
                    withAnimation(.easeInOut(duration: 0.2)) { phase = .setup }
                } label: {
                    if wrong.isEmpty { filled(again) } else {
                        Text(again).font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
    }

    private var again: String { start.hadith == .review ? "إنهاء المراجعة" : "اختبار جديد" }

    private func resultRow(_ r: QuizResult) -> some View {
        let opening = r.card.segs.lowerBound < r.card.item.lines.count
            ? AR.stripDiacritics(r.card.item.lines[r.card.segs.lowerBound])
                .replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
                .split(separator: " ").prefix(5).joined(separator: " ") : ""
        return HStack(spacing: 12) {
            Image(systemName: r.ok ? "checkmark" : r.skipped ? "forward.fill" : "xmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(r.ok ? Theme.teal : Theme.red)
                .frame(width: 28, height: 28)
                .background(Circle().fill(r.ok ? Theme.tealBg : Theme.redBg))
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: opening + " …").font(Theme.text(18)).lineLimit(1)
                Text(r.card.hadith.map { "\($0.hadith.title) · \($0.ask.name)" } ?? "\(r.card.item.title) · مقطع \(arNum(r.card.segs.lowerBound + 1))")
                    .font(.system(size: 12)).foregroundColor(Theme.sub).lineLimit(1)
            }
            Spacer(minLength: 8)
            if r.review != nil {
                Text("راجع").font(.system(size: 12.5, weight: .bold)).foregroundColor(Theme.teal)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(Theme.tealBg))
            }
            Text(r.skipped ? "تم تخطّيه" : r.mistakes > 0 ? "أخطاء: \(arNum(r.mistakes))" : r.missed > 0 ? "لم تُسمع: \(arNum(r.missed))" : "صحيح")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(r.ok ? Theme.teal : r.mistakes > 0 || r.skipped ? Theme.red : Theme.orange)
        }
        .frame(minHeight: 60)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    // MARK: pieces

    private func filled(_ t: String) -> some View {
        Text(t).font(.system(size: 15.5, weight: .bold)).foregroundColor(Theme.bg)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.ink))
    }

    private func roundButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.soft)
                .frame(width: 44, height: 44).background(Circle().fill(Theme.raised))
        }
        .accessibilityLabel(label)
    }

    private func sideButton(_ t: String, color: Color, border: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 14, weight: .semibold)).foregroundColor(color)
                .frame(width: 104, height: 46)
                .background(RoundedRectangle(cornerRadius: 14).stroke(border))
                .contentShape(Rectangle())
        }
    }
}

/// Pick the text to be tested on.
private struct TextPicker: View {
    let texts: [TextItem]
    let selected: String?
    let onPick: (TextItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var shown: [TextItem] {
        let q = AR.stripDiacritics(query).trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? texts : texts.filter { AR.stripDiacritics($0.title).contains(q) }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(Theme.sub)
                TextField("", text: $query, prompt: Text("ابحث عن نص").foregroundColor(Theme.faint)).startsRight()
            }
            .padding(.horizontal, 14).frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .padding(.horizontal, 20).padding(.top, 24)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { t in
                        Button { onPick(t); dismiss() } label: {
                            HStack {
                                TitleText(t.title, 20)
                                Spacer()
                                if t.title == selected { Image(systemName: "checkmark").foregroundColor(Theme.teal) }
                            }
                            .frame(minHeight: 54)
                            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                            .contentShape(Rectangle())
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .foregroundColor(Theme.ink)
        .readable()
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }
}

/// Pick the surahs and ajza' to be tested on: as many as wanted.
private struct SurahPicker: View {
    let ajza: [String]
    let surahs: [String]
    let onDone: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var chosen: Set<String>

    init(ajza: [String], surahs: [String], chosen: Set<String>, onDone: @escaping ([String]) -> Void) {
        self.ajza = ajza; self.surahs = surahs; self.onDone = onDone
        _chosen = State(initialValue: chosen)
    }

    private func shown(_ all: [String]) -> [String] {
        let q = AR.stripDiacritics(query).trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? all : all.filter { AR.stripDiacritics($0).contains(q) }
    }

    private func rows(_ head: String, _ all: [String]) -> some View {
        let list = shown(all)
        return Group {
            if !list.isEmpty {
                Text(head).font(.system(size: 14, weight: .bold)).foregroundColor(Theme.teal)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(list, id: \.self) { t in
                let on = chosen.contains(t)
                Button { if on { chosen.remove(t) } else { chosen.insert(t) } } label: {
                    HStack {
                        TitleText(t, 20)
                        Spacer()
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundColor(on ? Theme.teal : Theme.faint)
                    }
                    .frame(minHeight: 54)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(chosen.isEmpty ? "اختر السور والأجزاء" : "المختار: \(arNum(chosen.count))").font(.system(size: 20, weight: .bold))
                Spacer()
                if !chosen.isEmpty {
                    Button("مسح الكل") { chosen.removeAll() }
                        .font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.red)
                        .padding(.horizontal, 10).frame(minHeight: 44)
                }
                Button("تم") { onDone((ajza + surahs).filter(chosen.contains)); dismiss() }
                    .font(.system(size: 15, weight: .bold)).foregroundColor(Theme.bg)
                    .padding(.horizontal, 18).frame(minHeight: 44).background(Capsule().fill(Theme.ink))
            }
            .padding(.horizontal, 20).padding(.top, 18)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(Theme.sub)
                TextField("", text: $query, prompt: Text("ابحث عن سورة أو جزء").foregroundColor(Theme.faint)).startsRight()
            }
            .padding(.horizontal, 14).frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .padding(.horizontal, 20)
            ScrollView {
                LazyVStack(spacing: 0) {
                    rows("الأجزاء", ajza)
                    rows("السور", surahs)
                }
                .padding(.horizontal, 20)
            }
        }
        .foregroundColor(Theme.ink)
        .readable()
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }
}
