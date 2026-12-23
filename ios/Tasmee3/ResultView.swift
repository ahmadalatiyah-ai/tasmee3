import SwiftUI

/// «مراجعة»: how the reading went, the segments to look at again, and what to do next.
struct ResultView: View {
    @AppStorage(Pref.quranFont) private var quranFont = "khatt"
    @Environment(\.accessibilityDifferentiateWithoutColor) private var noColor
    @ObservedObject var session: Session
    @ObservedObject var voice: Voice
    let title: String
    var other = "نص آخر"
    /// Before a clip is played: the microphone must be closed.
    let onListen: () -> Void
    let onForgive: () -> Void
    let onReview: ([Int]) -> Void
    let onAgain: () -> Void
    let onOther: () -> Void
    /// Off for a test's question: only hearing it and taking a mark off.
    var actions = true
    @Environment(\.dismiss) private var dismiss
    /// Offered once, ever, after the first text is finished: «لاحقاً» and it never comes back.
    @State private var offer = false
    @State private var signing = false

    private var passed: [Word] { session.words.prefix(session.pos).filter { !$0.opt && !$0.prior } }
    /// Also the word the reading is held up at, when it was marked wrong: it can be heard too.
    private var weakIDs: [Int] {
        let p = session.pos
        return session.weakIDs + (p < session.words.count && session.words[p].state == .bad && !voice.runs([p]).isEmpty ? [p] : [])
    }
    private var weakSegs: [Int] {
        var out: [Int] = []
        for i in weakIDs where !out.contains(session.words[i].seg) { out.append(session.words[i].seg) }
        return out
    }
    private var good: Int { passed.filter { $0.state == .shown && !$0.revealed && !session.errAt.contains($0.id) }.count }
    private var revealed: Int { passed.filter(\.revealed).count }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(session.finished ? "النتيجة" : "مراجعة").font(.ui(20, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.ui(15, weight: .semibold))
                        .foregroundColor(Theme.soft)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Theme.raised))
                }
                .accessibilityLabel("إغلاق")
            }
            .padding(.horizontal, 20).padding(.top, 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.finished ? (session.weakIDs.isEmpty ? "ما شاء الله، بلا أي خطأ" : "أحسنت، أكملت النص") : title)
                            .font(Theme.text(26, bold: true))
                        Text(summaryLine).font(.ui(14)).foregroundColor(Theme.sub)
                    }

                    if offer { signInCard }

                    HStack(spacing: 8) {
                        stat(arNum(good), "صحيحة", Theme.teal)
                        stat(arNum(session.missedCount), "لم تُسمع", Theme.orange)
                        stat(arNum(revealed), "مكشوفة", Theme.ink.opacity(0.7))
                        stat(arNum(session.errs), "أخطاء", Theme.red)
                    }

                    if weakSegs.isEmpty {
                        Text(session.pos == 0 ? "ابدأ القراءة وستظهر هنا الكلمات التي تحتاج إلى مراجعة." : "لا توجد كلمات تحتاج إلى مراجعة حتى الآن.")
                            .font(.ui(14)).foregroundColor(Theme.sub)
                            .padding(.top, 10)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("للمراجعة").font(.ui(13, weight: .semibold)).foregroundColor(Theme.sub)
                            if !voice.runs(weakIDs).isEmpty {
                                Text("استمع إلى قراءتك، وإن كانت صحيحة فاضغط «قرأتها صحيحة» ليُحذف الخطأ.")
                                    .font(.ui(12.5)).foregroundColor(Theme.sub)
                            }
                        }
                        VStack(spacing: 0) {
                            ForEach(weakSegs, id: \.self) { seg in segRow(seg) }
                        }
                    }
                }
                .padding(20)
            }

            if actions { VStack(spacing: 10) {
                if !session.weakSegs.isEmpty {
                    Button { onReview(session.weakSegs); dismiss() } label: {
                        HStack(spacing: 6) {
                            Text("راجع الأخطاء").font(.ui(15, weight: .bold))
                            Text("(\(arNum(session.weakSegs.count)) \(session.weakSegs.count == 1 ? "مقطع" : "مقاطع"))")
                                .font(.ui(14)).opacity(0.7)
                        }
                        .foregroundColor(Theme.bg)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.ink))
                    }
                }
                HStack(spacing: 10) {
                    outline("أعد التسميع") { onAgain(); dismiss() }
                    outline(other) { dismiss(); onOther() }
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 16)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) } }
        }
        .foregroundColor(Theme.ink)
        .readable()
        .background(Theme.bg.ignoresSafeArea())
        .onDisappear { voice.stopPlaying() }
        .environment(\.layoutDirection, .rightToLeft)
        .sheet(isPresented: $signing) { AccountView() }
        .onAppear {
            let key = "signInOffered"
            guard session.finished, actions, Config.on("accounts"), Account.shared.email == nil,
                  !UserDefaults.standard.bool(forKey: key) else { return }
            UserDefaults.standard.set(true, forKey: key)
            offer = true
        }
    }

    private var signInCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("احفظ تقدّمك على كل أجهزتك").font(.ui(15, weight: .bold))
            Text("سجّل الدخول ليبقى حفظك ونصوصك معك إن غيّرت الجهاز. والتطبيق يعمل بدونه كما هو.")
                .font(.ui(13)).foregroundColor(Theme.sub)
            HStack(spacing: 10) {
                Button { signing = true; offer = false } label: {
                    Text("سجّل الدخول").font(.ui(14, weight: .bold)).foregroundColor(Theme.bg)
                        .padding(.horizontal, 16).frame(minHeight: 44).background(Capsule().fill(Theme.ink))
                }
                Button { offer = false } label: {
                    Text("لاحقاً").font(.ui(14, weight: .semibold)).foregroundColor(Theme.sub)
                        .padding(.horizontal, 12).frame(minHeight: 44)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
    }

    private var summaryLine: String {
        var parts: [String] = []
        if let a = session.accuracy { parts.append("الدقة \(arNum(a))٪") }
        parts.append("وصلت \(arNum(session.pos)) من \(arNum(session.words.count)) كلمة")
        return parts.joined(separator: " · ")
    }

    private func stat(_ n: String, _ label: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text(n).font(.ui(24, weight: .bold)).foregroundColor(c)
            Text(label).font(.ui(12)).foregroundColor(Theme.sub)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
    }

    /// One segment, with the words to look at coloured.
    private func segRow(_ seg: Int) -> some View {
        let ws = session.words.filter { $0.seg == seg }
        let quran = ws.contains { !$0.shown.isEmpty }
        let weak = Set(weakIDs)
        let line = ws.reduce(Text("")) { acc, w in
            if w.glue { return acc }
            let c: Color
            let marked = session.errAt.contains(w.id) || w.state == .missed
            if session.errAt.contains(w.id) { c = Theme.red }
            else if w.state == .missed { c = Theme.orange }
            else if w.revealed { c = Theme.weakInk }
            else if w.opt { c = Theme.optional }
            else { c = Theme.ink.opacity(weak.contains(w.id) ? 1 : 0.75) }
            // (Not by colour alone, where the reader asked for that.)
            return acc + Text(w.display(amiri: quranFont == "amiri") + " ").foregroundColor(c).underline(noColor && marked)
        }
        // The words the colours point at, in words (for VoiceOver).
        let wrong = ws.filter { session.errAt.contains($0.id) }.map(\.txt)
        let missed = ws.filter { $0.state == .missed && !session.errAt.contains($0.id) }.map(\.txt)
        let marks = [wrong.isEmpty ? nil : "أخطاء: " + wrong.joined(separator: "، "),
                     missed.isEmpty ? nil : "لم تُسمع: " + missed.joined(separator: "، ")].compactMap { $0 }.joined(separator: ". ")
        return VStack(alignment: .leading, spacing: 4) {
            Text("مقطع \(arNum(seg + 1))").font(.ui(12)).foregroundColor(Theme.sub)
            line.font(quran ? Theme.quran(20, font: quranFont) : Theme.text(20)).lineSpacing(2)
                .accessibilityValue(marks)
            ForEach(voice.runs(ws.map(\.id).filter(weak.contains)), id: \.self) { runRow($0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    /// Words to look at that share a recording: hear it, and take the mark off.
    private func runRow(_ run: [Int]) -> some View {
        let on = voice.playing == run.first
        let text = run.map { session.words[$0].txt }.joined(separator: " ")
        return HStack(spacing: 10) {
            Button { onListen(); voice.toggle(run) } label: {
                HStack(spacing: 10) {
                    Image(systemName: on ? "stop.fill" : "play.fill")
                        .font(.ui(14, weight: .semibold))
                        .foregroundColor(on ? Theme.bg : Theme.teal)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(on ? Theme.teal : Theme.tealBg))
                        .environment(\.layoutDirection, .leftToRight)
                    Text(verbatim: text).font(Theme.text(18)).foregroundColor(Theme.ink).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel(on ? "إيقاف" : "استمع إلى قراءتك: \(text)")
            Button { voice.stopPlaying(); withAnimation { session.forgive(run) }; onForgive() } label: {
                Text("قرأتها صحيحة").font(.ui(13, weight: .semibold)).foregroundColor(Theme.tealSoft)
                    .padding(.horizontal, 12).frame(minHeight: 36)
                    .background(Capsule().stroke(Theme.line))
                    .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .frame(minHeight: 44)
    }

    private func outline(_ t: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.ui(15, weight: .semibold))
                .foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
        }
    }
}
