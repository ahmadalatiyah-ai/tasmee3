import SwiftUI

/// Height every word takes on screen, hidden or shown, so lines don't jump when a
/// box turns into text.
private let wordHeight: CGFloat = 46
private let textSize: CGFloat = 27

struct WordView: View {
    let word: Word
    let isCursor: Bool
    let hint: Bool
    let peek: Bool

    var body: some View {
        HStack(spacing: 4) {
            if word.open { bracket("[") }
            wordBody
            if word.close { bracket("]") }
        }
        .frame(height: wordHeight)
    }

    /// Brackets are laid out in the app's RTL direction; force LTR inside the Text so the
    /// glyph isn't mirrored a second time, and pick the one that opens toward the words.
    private func bracket(_ b: String) -> some View {
        Text(b == "[" ? "]" : "[")
            .font(.system(size: 24, weight: .semibold))
            .foregroundColor(Theme.optional)
            .environment(\.layoutDirection, .leftToRight)
    }

    private var boxWidth: CGFloat { CGFloat(max(word.n.count, 2)) * 10 + 14 }

    private var wordBody: some View {
        ZStack {
            switch word.state {
            case .shown:
                Text(word.txt).font(Theme.text(textSize))
                    .foregroundColor(word.revealed ? Theme.ink.opacity(0.55) : Theme.ink)
            case .skipped:
                Text(word.txt).font(Theme.text(textSize)).italic().foregroundColor(Theme.optional)
            case .missed:
                Text(word.txt).font(Theme.text(textSize)).foregroundColor(Theme.orange)
            case .hidden, .bad:
                if peek {
                    Text(word.txt).font(Theme.text(textSize))
                        .foregroundColor(word.state == .bad ? Theme.red : Theme.ink.opacity(0.28))
                } else {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(word.state == .bad ? Theme.red.opacity(0.35) : Theme.box)
                        .frame(width: boxWidth, height: 32)
                        .overlay {
                            if hint {
                                Text(String(AR.stripDiacritics(word.txt).prefix(1)))
                                    .font(Theme.text(20))
                                    .foregroundColor(Theme.sub)
                            }
                        }
                }
            }
        }
        .padding(.horizontal, 2)
        .overlay(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(isCursor ? Theme.teal : Color.clear)
                .frame(height: 3)
                .offset(y: -2)
        }
        .background {
            if isCursor {
                GeometryReader { g in
                    Color.clear.preference(key: CursorFrameKey.self, value: g.frame(in: .named("scroll")))
                }
            }
        }
    }
}

struct ReadingView: View {
    @ObservedObject var session: Session
    @ObservedObject var speech: SpeechEngine
    let item: TextItem
    let onBack: () -> Void

    @State private var hint = false
    @State private var peek = false
    @State private var tracker = ScrollTracker()

    var body: some View {
        VStack(spacing: 0) {
            topBar
            badges
            textArea
            bottom
        }
        .background(Theme.bg.ignoresSafeArea())
        .foregroundColor(Theme.ink)
        .onChange(of: session.pos) { p in
            Progress.save(item.title, pos: p, total: session.words.count)
        }
    }

    // MARK: top

    private var progress: Double {
        session.words.isEmpty ? 0 : Double(session.pos) / Double(session.words.count)
    }

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button { speech.stop(); onBack() } label: {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Theme.soft)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.raised))
                }
                .accessibilityLabel("رجوع")
                Text(item.title)
                    .font(.system(size: 18, weight: .bold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.box)
                    Capsule().fill(Theme.teal).frame(width: g.size.width * progress)
                }
                .environment(\.layoutDirection, .rightToLeft)
            }
            .frame(height: 5)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var badges: some View {
        HStack(spacing: 6) {
            badge("أخطاء \(arNum(session.errs))", fg: Theme.red, bg: Color(hex: 0x3A1D1C))
            if session.missedCount > 0 {
                badge("لم تُسمع \(arNum(session.missedCount))", fg: Theme.orange, bg: Color(hex: 0x3A2A17))
            }
            if let a = session.accuracy {
                badge("دقة \(arNum(a))٪", fg: Theme.tealSoft, bg: Theme.tealBg)
            }
            Spacer(minLength: 0)
            Text("\(arNum(session.pos))/\(arNum(session.words.count))")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Theme.sub)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func badge(_ t: String, fg: Color, bg: Color) -> some View {
        Text(t)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundColor(fg)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 9).fill(bg))
    }

    // MARK: text

    private var segments: [(Int, [Int])] {
        var out: [(Int, [Int])] = []
        for w in session.words {
            if let last = out.last, last.0 == w.seg {
                out[out.count - 1].1.append(w.id)
            } else {
                out.append((w.seg, [w.id]))
            }
        }
        return out
    }

    private var textArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .trailing, spacing: 14) {
                    ForEach(segments, id: \.0) { item in
                        FlowLayout(spacing: 8, lineSpacing: 2) {
                            ForEach(item.1, id: \.self) { i in
                                WordView(word: session.words[i], isCursor: i == session.cursor,
                                         hint: hint, peek: peek)
                                    .id(i)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
            }
            .coordinateSpace(name: "scroll")
            .background {
                GeometryReader { g in
                    Color.clear
                        .onAppear { tracker.viewportHeight = g.size.height }
                        .onChange(of: g.size.height) { h in tracker.viewportHeight = h }
                }
            }
            .onPreferenceChange(CursorFrameKey.self) { f in tracker.cursorFrame = f }
            .onChange(of: session.cursor) { c in
                // Wait for the new layout, then scroll only if the cursor left the
                // comfortable reading zone, so the text stays still while reading a page.
                DispatchQueue.main.async { followCursor(c, proxy: proxy) }
            }
            .onAppear {
                let c = session.cursor
                DispatchQueue.main.async { proxy.scrollTo(c, anchor: UnitPoint(x: 0.5, y: 0.25)) }
            }
        }
    }

    private func followCursor(_ c: Int, proxy: ScrollViewProxy) {
        let h = tracker.viewportHeight
        guard h > 0 else { return }
        if let f = tracker.cursorFrame, f.minY >= 0, f.maxY <= h * 0.8 { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            proxy.scrollTo(c, anchor: UnitPoint(x: 0.5, y: 0.25))
        }
    }

    // MARK: bottom

    private var statusLine: String {
        speech.listening ? session.message : (speech.status.isEmpty ? session.message : speech.status)
    }

    private var bottom: some View {
        VStack(spacing: 12) {
            VStack(spacing: 3) {
                Text(statusLine)
                    .font(.system(size: 13))
                    .foregroundColor(Theme.sub)
                    .lineLimit(1)
                // Always reserve this line so the text area above doesn't resize while speaking.
                Text(session.heardNow.isEmpty ? " " : "سُمع: " + session.heardNow)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.tealSoft.opacity(0.8))
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            HStack(spacing: 8) {
                chip("تلميح", icon: "lightbulb", on: hint) { hint.toggle() }
                chip("إظهار الكل", icon: "eye", on: peek) { peek.toggle() }
                chip("اكشف الجملة", icon: "text.append", on: false) { session.revealSentence() }
            }
            HStack {
                sideButton("إعادة", icon: "arrow.counterclockwise") {
                    speech.stop()
                    session.resetProgress()
                    Progress.clear(item.title)
                }
                Spacer()
                micButton
                Spacer()
                sideButton("اكشف الكلمة", icon: "eye.circle") { session.revealWord() }
            }
            .padding(.horizontal, 8)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Theme.bg.overlay(alignment: .top) { Rectangle().fill(Color(hex: 0x1C2629)).frame(height: 1) })
    }

    private func chip(_ t: String, icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                Text(t).font(.system(size: 13.5, weight: .semibold))
            }
            .foregroundColor(on ? Theme.bg : Theme.soft)
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 19)
                    .fill(on ? Theme.ink : Theme.card)
                    .overlay(RoundedRectangle(cornerRadius: 19).stroke(on ? Color.clear : Theme.line))
            )
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func sideButton(_ t: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 20))
                Text(t).font(.system(size: 12, weight: .semibold))
            }
            .foregroundColor(Theme.soft)
            .frame(width: 96, height: 56)
        }
    }

    private var micButton: some View {
        Button { speech.toggle() } label: {
            ZStack {
                if speech.listening { PulseRing() }
                Circle().fill(speech.listening ? Theme.teal : Theme.ink)
                Image(systemName: speech.listening ? "stop.fill" : "mic.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(Theme.bg)
            }
            .frame(width: 76, height: 76)
        }
        .accessibilityLabel(speech.listening ? "أوقف" : "ابدأ القراءة")
    }
}

private struct PulseRing: View {
    @State private var on = false
    var body: some View {
        Circle()
            .fill(Theme.teal)
            .scaleEffect(on ? 1.55 : 1)
            .opacity(on ? 0 : 0.5)
            .onAppear {
                withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { on = true }
            }
    }
}
