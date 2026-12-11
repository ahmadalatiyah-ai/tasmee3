import SwiftUI
import UIKit

/// Lays subviews out in wrapping lines from the leading edge.
/// SwiftUI mirrors custom layouts under `.rightToLeft`, so with the app's RTL environment
/// the words start at the right edge. Placing them from the right by hand here would be
/// mirrored a second time and come out left-to-right.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += lineH + lineSpacing; lineH = 0 }
            x += s.width + spacing
            lineH = max(lineH, s.height)
        }
        return CGSize(width: width, height: y + lineH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += lineH + lineSpacing; lineH = 0 }
            v.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(s))
            x += s.width + spacing
            lineH = max(lineH, s.height)
        }
    }
}

/// Frame of the cursor word, in the scroll view's visible coordinate space.
struct CursorFrameKey: PreferenceKey {
    static var defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        if let n = nextValue() { value = n }
    }
}

/// Plain holder so frame updates while scrolling don't re-render the whole text.
final class ScrollTracker {
    var cursorFrame: CGRect?
    var viewportHeight: CGFloat = 0
}

struct WordView: View {
    let word: Word
    let isCursor: Bool

    var body: some View {
        HStack(spacing: 4) {
            if word.open { bracket("[") }
            wordBody
            if word.close { bracket("]") }
        }
    }

    /// Brackets are laid out in the app's RTL direction; force LTR inside the Text so the
    /// glyph isn't mirrored a second time, and pick the one that opens toward the words.
    private func bracket(_ b: String) -> some View {
        Text(b == "[" ? "]" : "[")
            .font(.system(size: 26, weight: .semibold))
            .foregroundColor(.gray)
            .environment(\.layoutDirection, .leftToRight)
    }

    private var wordBody: some View {
        ZStack {
            switch word.state {
            case .shown:
                Text(word.txt).font(.system(size: 26)).foregroundColor(.white)
            case .skipped:
                Text(word.txt).font(.system(size: 26)).italic().foregroundColor(.gray)
            case .missed:
                Text(word.txt).font(.system(size: 26)).foregroundColor(.orange)
            case .hidden, .bad:
                RoundedRectangle(cornerRadius: 5)
                    .fill(word.state == .bad ? Color.red.opacity(0.45) : Color.white.opacity(0.10))
                    .frame(width: CGFloat(max(word.n.count, 2)) * 10 + 14, height: 30)
            }
        }
        .padding(.horizontal, 2)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(isCursor ? Color.orange : Color.clear)
                .frame(height: 3)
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

struct ContentView: View {
    @StateObject private var session = Session()
    @StateObject private var speech = SpeechEngine()
    @State private var texts: [TextItem] = []
    @State private var current: TextItem?
    @State private var showSettings = false
    @State private var useHints = true
    @State private var onDevice = false
    @State private var autoSkip = false
    @State private var tracker = ScrollTracker()

    private var cats: [String] {
        var seen: [String] = []
        for t in texts where !seen.contains(t.cat) { seen.append(t.cat) }
        return seen
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .trailing, spacing: 18) {
                        ForEach(segments, id: \.0) { item in
                            FlowLayout {
                                ForEach(item.1, id: \.self) { i in
                                    WordView(word: session.words[i], isCursor: i == session.cursor)
                                        .id(i)
                                }
                            }
                        }
                    }
                    .padding()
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
            }
            Divider()
            footer
        }
        .onAppear(perform: setup)
        .sheet(isPresented: $showSettings) { settings }
    }

    // MARK: pieces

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

    private var header: some View {
        HStack {
            Menu {
                ForEach(cats, id: \.self) { cat in
                    Menu(cat) {
                        ForEach(texts.filter { $0.cat == cat }) { t in
                            Button(t.title) { select(t) }
                        }
                    }
                }
            } label: {
                Label(current?.title ?? "اختر نصاً", systemImage: "chevron.down")
                    .lineLimit(1)
            }
            Spacer()
            Text("أخطاء \(session.errs)")
                .foregroundColor(.red)
                .font(.footnote)
            if session.missedCount > 0 {
                Text("لم تُسمع \(session.missedCount)")
                    .foregroundColor(.orange)
                    .font(.footnote)
            }
            Text("\(session.pos)/\(session.words.count)")
                .font(.footnote)
            Button { showSettings = true } label: { Image(systemName: "gearshape") }
        }
        .padding()
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Text(speech.listening ? session.message : (speech.status.isEmpty ? session.message : speech.status))
                .font(.footnote)
                .foregroundColor(.secondary)
                .lineLimit(1)
            // Always reserve this line so the text area above doesn't resize while speaking.
            Text(session.heardNow.isEmpty ? " " : "سُمع: " + session.heardNow)
                .font(.caption)
                .foregroundColor(.cyan)
                .lineLimit(1)
                .truncationMode(.head)
            HStack(spacing: 12) {
                Button("إعادة") { speech.stop(); session.resetProgress() }
                Button { speech.toggle() } label: {
                    Image(systemName: speech.listening ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.system(size: 52))
                        .foregroundColor(speech.listening ? .red : .white)
                }
                Button("اكشف الكلمة") { session.revealWord() }
                Button("اكشف الجملة") { session.revealSentence() }
            }
            .buttonStyle(.bordered)
        }
        .padding()
    }

    private var settings: some View {
        NavigationStack {
            Form {
                Section("تجربة التعرف") {
                    Toggle("تلميح النص المتوقع لآبل", isOn: $useHints)
                    Toggle("المعالجة على الجهاز فقط", isOn: $onDevice)
                    Toggle("تخطي تلقائي للكلمات الضائعة", isOn: $autoSkip)
                }
                Section("سجل الجلسة") {
                    Button("نسخ السجل") {
                        UIPasteboard.general.string = session.log.joined(separator: "\n")
                    }
                    ShareLink(item: session.log.isEmpty ? "لا يوجد سجل" : session.log.joined(separator: "\n"))
                    Text("عدد الأخطاء: \(session.errs) — أحداث السجل: \(session.log.count)")
                        .font(.footnote)
                }
            }
            .navigationTitle("الإعدادات")
            .toolbar { Button("تم") { applySettings(); showSettings = false } }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    // MARK: logic

    private func followCursor(_ c: Int, proxy: ScrollViewProxy) {
        let h = tracker.viewportHeight
        guard h > 0 else { return }
        if let f = tracker.cursorFrame, f.minY >= 0, f.maxY <= h * 0.8 { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            proxy.scrollTo(c, anchor: UnitPoint(x: 0.5, y: 0.25))
        }
    }

    private func setup() {
        guard texts.isEmpty else { return }
        if let url = Bundle.main.url(forResource: "texts", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let arr = try? JSONDecoder().decode([TextItem].self, from: data) {
            // Hidden for now at the owner's request; the texts stay in texts.json.
            let hidden: Set<String> = ["دعاء الجوشن الكبير", "دعاء ابي حمزة الثمالي"]
            texts = arr.filter { !hidden.contains($0.title) }
            if let first = texts.first(where: { $0.title.contains("عاشوراء") }) ?? texts.first { select(first) }
        } else {
            speech.status = "ملف texts.json غير موجود في المشروع"
        }
        speech.onTaskStart = { session.taskStarted() }
        speech.onWords = { words, final in
            session.heardNow = words.suffix(8).joined(separator: " ")
            session.feed(words, final: final)
            if final {
                LogFile.write("سُمع (نهائي): \(words.joined(separator: " ")) — الموضع \(session.pos)")
                session.taskStarted()
            }
        }
        speech.hints = { hintStrings() }
    }

    private func select(_ t: TextItem) {
        speech.stop()
        current = t
        session.load(t)
    }

    private func applySettings() {
        speech.useHints = useHints
        speech.onDeviceOnly = onDevice
        session.autoSkip = autoSkip
    }

    /// Next words of the expected text, as hints for Apple's recogniser.
    private func hintStrings() -> [String] {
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
