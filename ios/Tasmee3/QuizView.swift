import SwiftUI
import UIKit

/// Where the recogniser's words go: the reading on screen, or the test on top of it.
final class HeardBy {
    var session: Session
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
}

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
    @AppStorage("quizCount") private var count = 10
    @AppStorage("quizLength") private var length = 1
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
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
        .onAppear(perform: prepare)
        .onDisappear { speech.stop() }
        .onChange(of: session.finished) { f in if f && phase == .asking { answer(skipped: false) } }
        .onChange(of: session.errs) { [old = session.errs] new in
            if haptics && new > old { UINotificationFeedbackGenerator().notificationOccurred(.error) }
        }
        .sheet(isPresented: $picking) {
            TextPicker(texts: texts, selected: text?.title) { t in
                if t.title != text?.title { range = nil }
                text = t; source = .one
            }
        }
        .confirmationDialog("تنهي الاختبار؟", isPresented: $leaving, titleVisibility: .visible) {
            if !results.isEmpty { Button("شوف نتيجتي") { speech.stop(); withAnimation { phase = .result } } }
            Button("اطلع من الاختبار", role: .destructive) { dismiss() }
            Button("كمّل الاختبار", role: .cancel) {}
        }
    }

    // MARK: setup

    private func prepare() {
        guard !ready else { return }
        ready = true
        doneTexts = texts.filter { Progress.done($0.title) }
        if let t = start.text {
            text = t; range = start.range; source = .one
        } else {
            text = texts.first { $0.title == Progress.last } ?? texts.first
            source = doneTexts.isEmpty ? .one : .done
        }
        findWeak()
    }

    private func findWeak() {
        let hard = texts.map { ($0, Progress.weak($0.title)) }.filter { !$0.1.isEmpty }
        DispatchQueue.global(qos: .userInitiated).async {
            let pools = hard.map { QuizPool(item: $0.0, starts: Quiz.segments(of: $0.0, holding: $0.1)) }
                .filter { !$0.starts.isEmpty }
            DispatchQueue.main.async {
                weakPools = pools
                if pools.isEmpty && source == .weak { source = .one }
            }
        }
    }

    private func pools() -> [QuizPool] {
        switch source {
        case .done: return doneTexts.map { QuizPool(item: $0) }
        case .one: return text.map { [QuizPool(item: $0, range: range)] } ?? []
        case .weak: return weakPools
        }
    }

    private func begin() {
        let p = pools(), n = count, l = length
        making = true; nothing = false
        DispatchQueue.global(qos: .userInitiated).async {
            let c = Quiz.make(p, count: n, length: l)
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
                Text("اختبرني").font(.system(size: 22, weight: .bold))
                Spacer()
            }
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("كيف يشتغل؟").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.tealSoft)
                        Text("يطلع لك بداية مقطع من مكان عشوائي، وانت تكمّل الباقي من حفظك. كل كلمة تكشفها تنحسب غلط.")
                            .font(.system(size: 14.5)).lineSpacing(5).foregroundColor(Color(hex: 0xD6E8E2))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(RoundedRectangle(cornerRadius: 20).fill(Color(hex: 0x16352F)))

                    section("من وين أختبرك؟") {
                        VStack(spacing: 8) {
                            sourceRow(.one, "نص واحد", textLabel, enabled: text != nil) {
                                Button { picking = true } label: {
                                    Text("غيّر").font(.system(size: 13.5, weight: .semibold)).foregroundColor(Theme.tealSoft)
                                        .padding(.horizontal, 12).frame(height: 44)
                                }
                                .accessibilityLabel("غيّر النص")
                            }
                            sourceRow(.done, "كل اللي خلصته",
                                      doneTexts.isEmpty ? "ما خلصت ولا نص لين الحين" : "النصوص اللي عليها «تم» · \(arNum(doneTexts.count))",
                                      enabled: !doneTexts.isEmpty) { EmptyView() }
                            sourceRow(.weak, "مقاطعي الضعيفة",
                                      weakCount == 0 ? "ما عندك مقاطع ضعيفة" : "اللي غلطت فيها قبل · \(arNum(weakCount))",
                                      enabled: weakCount > 0) { EmptyView() }
                        }
                    }
                    section("عدد الأسئلة") {
                        segments([5, 10, 15, 20].map { ($0, arNum($0)) }, $count)
                    }
                    section("طول كل سؤال") {
                        segments([(1, "مقطع"), (2, "مقطعين"), (3, "٣ مقاطع")], $length)
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
            }

            VStack(spacing: 8) {
                if nothing {
                    Text("المقاطع هنا قصيرة وما تكفي لسؤال. اختر نص أو نطاق أكبر.")
                        .font(.system(size: 13)).foregroundColor(Theme.orange)
                }
                Button { begin() } label: { filled("ابدأ الاختبار") }
                    .disabled(making || pools().isEmpty)
                    .opacity(making || pools().isEmpty ? 0.5 : 1)
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 12)
            .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0x1C2629)).frame(height: 1) }
        }
    }

    private func sourceRow<T: View>(_ s: Source, _ title: String, _ sub: String, enabled: Bool,
                                    @ViewBuilder trailing: () -> T) -> some View {
        let on = source == s
        return HStack(spacing: 4) {
            Button { source = s; nothing = false } label: {
                HStack(spacing: 12) {
                    Circle().strokeBorder(on ? Theme.teal : Color(hex: 0x3A4648), lineWidth: on ? 6 : 2)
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
        .background(RoundedRectangle(cornerRadius: 16).fill(on ? Color(hex: 0x132A25) : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Theme.teal : Color(hex: 0x222D30), lineWidth: on ? 1.5 : 1))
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
        session.load(c.item, segs: Set(c.segs))
        session.restore(c.prompt)
        heardBy.prompt = c.prompt
        heardBy.session = session
    }

    private func answer(skipped: Bool) {
        guard !answered else { return }
        answered = true
        keepListening = speech.listening
        speech.stop()
        let r = QuizResult(card: cards[at], session: session, skipped: skipped)
        results.append(r)
        // A skipped question counts as weak at the word the reader was stuck on.
        Progress.recordWeak(session, stuck: skipped)
        if haptics && r.ok { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    }

    private func next() {
        if !answered { answer(skipped: true) }
        guard at + 1 < cards.count else {
            withAnimation(.easeInOut(duration: 0.2)) { phase = .result }
            return
        }
        show(at + 1)
        if keepListening { speech.start() }
    }

    private var asking: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    roundButton("xmark", "إنهاء الاختبار") { leaving = true }
                    Text("سؤال \(arNum(at + 1)) من \(arNum(cards.count))").font(.system(size: 18, weight: .bold))
                    Spacer()
                    Text("صح \(arNum(results.filter(\.ok).count))")
                        .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.tealSoft)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.tealBg))
                }
                HStack(spacing: 4) {
                    ForEach(cards.indices, id: \.self) { i in
                        Capsule()
                            .fill(i < results.count ? (results[i].ok ? Theme.teal : Theme.orange) : i == at ? Theme.ink : Color(hex: 0x222D30))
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
                sideButton("اكشف كلمة", color: Theme.orange, border: Color(hex: 0x5A4220)) { session.revealWord() }
                    .disabled(answered).opacity(answered ? 0.35 : 1)
                Spacer()
                MicButton(speech: speech).disabled(answered).opacity(answered ? 0.35 : 1)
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
            Text("\(c.item.title) · مقطع \(arNum(c.segs.lowerBound + 1))")
                .font(.system(size: 12.5)).foregroundColor(Theme.sub).lineLimit(1)
            ScrollViewReader { proxy in
                ScrollView {
                    FlowLayout(spacing: 7, lineSpacing: 2) {
                        ForEach(session.words) { w in
                            WordView(word: w, isCursor: !answered && w.id == session.cursor, hint: false, peek: false,
                                     size: fontSize, tashkeel: tashkeel, tint: tint(w))
                                .equatable()
                                .id(w.id)
                        }
                    }
                    .id(c.id)
                }
                .onChange(of: session.cursor) { i in
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(i) }
                }
            }
            Text(note.0).font(.system(size: 13.5)).foregroundColor(note.1)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 24).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color(hex: 0x222D30)))
    }

    private func tint(_ w: Word) -> Color? {
        if w.prior { return Theme.tealSoft }
        if session.errAt.contains(w.id) && answered { return Theme.red }
        if w.revealed { return Color(hex: 0xF4D98B) }
        return nil
    }

    private var note: (String, Color) {
        if answered, let r = results.last {
            if r.mistakes > 0 {
                return (r.mistakes == 1 ? "غلط واحد في هذا السؤال" : "الأغلاط في هذا السؤال: \(arNum(r.mistakes))", Theme.red)
            }
            if r.missed > 0 { return ("كلمات ما سمعتها زين: \(arNum(r.missed)) (بالبرتقالي)", Theme.orange) }
            return ("ممتاز، بدون ولا غلط", Theme.teal)
        }
        if session.pos < session.words.count, session.words[session.pos].state == .bad {
            return ("غلط، أعد الكلمة أو اضغط «اكشف كلمة»", Theme.red)
        }
        if !speech.listening {
            return (speech.status.isEmpty ? "اضغط الميكروفون وكمّل من حفظك" : speech.status, Theme.sub)
        }
        return ("كمّل من حفظك…", Theme.sub)
    }

    // MARK: result

    private var wrong: [QuizResult] { results.filter { !$0.ok } }

    private var result: some View {
        let good = results.count - wrong.count
        return VStack(spacing: 18) {
            HStack(spacing: 10) {
                roundButton("xmark", "إغلاق") { dismiss() }
                Text("نتيجة الاختبار").font(.system(size: 18, weight: .bold))
                Spacer()
            }
            VStack(spacing: 4) {
                Text("\(arNum(good)) من \(arNum(results.count))").font(.system(size: 46, weight: .bold)).foregroundColor(Theme.teal)
                Text(wrong.isEmpty ? "ما شاء الله، بدون ولا غلط" : good * 10 >= results.count * 7 ? "أحسنت" : "يبيلها مراجعة")
                    .font(Theme.text(24, bold: true))
            }
            ScrollView {
                LazyVStack(spacing: 0) { ForEach(results) { r in resultRow(r) } }
            }
            HStack(spacing: 10) {
                if !wrong.isEmpty {
                    Button { begin(wrong.map(\.card).shuffled()) } label: { filled("درّبني على الأخطاء") }
                }
                Button { findWeak(); withAnimation(.easeInOut(duration: 0.2)) { phase = .setup } } label: {
                    if wrong.isEmpty { filled("اختبار جديد") } else {
                        Text("اختبار جديد").font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
    }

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
                .background(Circle().fill(r.ok ? Theme.tealBg : Color(hex: 0x3A1D1C)))
            VStack(alignment: .leading, spacing: 0) {
                Text(opening + " …").font(Theme.text(18)).lineLimit(1)
                Text("\(r.card.item.title) · مقطع \(arNum(r.card.segs.lowerBound + 1))")
                    .font(.system(size: 12)).foregroundColor(Theme.sub).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(r.skipped ? "تخطّيته" : r.mistakes > 0 ? "أغلاط: \(arNum(r.mistakes))" : r.missed > 0 ? "لم تُسمع: \(arNum(r.missed))" : "صح")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(r.ok ? Theme.teal : r.mistakes > 0 || r.skipped ? Theme.red : Theme.orange)
        }
        .frame(minHeight: 60)
        .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0x1C2629)).frame(height: 1) }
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
                TextField("", text: $query, prompt: Text("ابحث عن نص").foregroundColor(Color(hex: 0x5C6866)))
            }
            .padding(.horizontal, 14).frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .padding(.horizontal, 20).padding(.top, 24)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(shown) { t in
                        Button { onPick(t); dismiss() } label: {
                            HStack {
                                Text(t.title).font(Theme.text(20)).lineLimit(1)
                                Spacer()
                                if t.title == selected { Image(systemName: "checkmark").foregroundColor(Theme.teal) }
                            }
                            .frame(minHeight: 54)
                            .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0x1C2629)).frame(height: 1) }
                            .contentShape(Rectangle())
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .foregroundColor(Theme.ink)
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
    }
}
