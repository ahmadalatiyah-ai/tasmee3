import SwiftUI
import UIKit


struct WordView: View, Equatable {
    let word: Word
    let isCursor: Bool
    let hint: Bool
    let peek: Bool
    var weak = false
    /// Got wrong time after time: red until read right on three days.
    var chronic = false
    var size: CGFloat = 27
    var tashkeel = true
    /// Read, but kept covered until its segment is finished («الجملة كاملة» setting).
    var hold = false
    /// Colour of the uncovered word, when it isn't the usual one for its state.
    var tint: Color? = nil
    /// In the mushaf's pages: the word as its page's font draws it, and that font's name.
    var glyph: String? = nil
    var glyphFont = ""

    /// Height every word takes on screen, hidden or shown, so lines don't jump when a
    /// box turns into text.
    private var wordHeight: CGFloat { (size * (glyph == nil ? 1.7 : 1.6)).rounded() }
    private var textSize: CGFloat { size }
    /// The Qur'an's font (`Pref.quranFont`).
    var quranFont = "khatt"
    private var shownText: String {
        if let glyph { return glyph }
        let s = word.display(amiri: quranFont == "amiri")
        return tashkeel ? s : AR.stripDiacritics(s)
    }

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
            .font(.ui(24, weight: .semibold))
            .foregroundColor(Theme.optional)
            .environment(\.layoutDirection, .leftToRight)
    }

    /// What the word's colour says, in words (for VoiceOver), and whether it is a colour that marks
    /// the word: with «Differentiate Without Colour» on, such a word is underlined too.
    private var stateName: String {
        if word.state == .bad || (word.wrong && word.state == .shown) { return "خطأ" }
        return word.state == .missed ? "لم تُسمع" : ""
    }
    /// (Given by the screen: a view that is compared, as this one is, reads nothing itself.)
    var noColor = false

    private var covered: Bool {
        switch word.state {
        case .shown: return hold && !peek
        case .hidden, .bad: return !peek
        case .skipped, .missed: return false
        }
    }

    private var textColor: Color {
        // Passed in red: said as another word and never read right (a du'a, not in strict recitation).
        if word.wrong, word.state == .shown { return Theme.red }
        if let tint, word.state == .shown || word.state == .skipped { return tint }
        // Reading from the open text: every word in full colour, read or not.
        if peek { return word.state == .bad ? Theme.red : word.state == .missed ? Theme.orange : Theme.ink }
        switch word.state {
        case .shown: return word.revealed ? Theme.ink.opacity(0.55) : Theme.ink
        case .skipped: return Theme.optional
        case .missed: return Theme.orange
        case .bad: return Theme.red
        case .hidden: return chronic ? Theme.red.opacity(0.6) : weak ? Theme.weakInk.opacity(0.5) : Theme.ink.opacity(0.28)
        }
    }

    private var coverColor: Color {
        switch word.state {
        case .shown: return Theme.teal.opacity(0.25)
        case .bad: return Theme.red.opacity(0.5)
        default: return isCursor ? Theme.teal.opacity(0.6) : chronic ? Theme.redLine : weak ? Theme.weakBg : Theme.box
        }
    }

    /// The real text is always laid out, only invisible while covered. The cover is drawn
    /// over it and never takes part in layout, so uncovering a word cannot move anything.
    private var wordBody: some View {
        Text(verbatim: shownText)
            .font(glyph != nil ? .custom(glyphFont, fixedSize: textSize) : word.shown.isEmpty ? Theme.text(textSize, fixed: true) : Theme.quran(textSize, font: quranFont))
            .underline(noColor && !stateName.isEmpty)
            .lineLimit(1)
            .fixedSize()
            .foregroundColor(textColor)
            .background {
                if peek {
                    if isCursor { RoundedRectangle(cornerRadius: 8).fill(Theme.bandWord).padding(.horizontal, -5).frame(height: size * 1.5) }
                } else if (weak || chronic) && word.state == .shown {
                    RoundedRectangle(cornerRadius: 6).fill(chronic ? Theme.redBg : Theme.weakBg.opacity(0.6))
                }
            }
            .opacity(covered ? 0 : 1)
            .accessibilityHidden(covered)
            .accessibilityValue(stateName)
            .overlay {
                if covered {
                    let letter = hint && word.state != .shown
                    RoundedRectangle(cornerRadius: letter ? 7 : size * 0.2)
                        .fill(coverColor)
                        .frame(height: (size * (letter ? 1.1 : 0.4)).rounded())
                        .overlay {
                            if letter {
                                Text(verbatim: String(AR.stripDiacritics(word.txt).prefix(1)))
                                    .font(Theme.text(size * 0.75, fixed: true))
                                    .foregroundColor(Theme.sub)
                                    .fixedSize()
                            }
                        }
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.18), value: covered)
        .padding(.horizontal, glyph == nil ? 2 : 0)
        .overlay(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(isCursor && !covered && !peek ? Theme.teal : Color.clear)
                .frame(height: 3)
                .offset(y: -2)
        }
        .background {
            if isCursor {
                GeometryReader { g in
                    Color.clear.preference(key: CursorFrameKey.self, value: CursorFrame(word: word.id, rect: g.frame(in: .named("scroll"))))
                }
            }
        }
    }
}

struct ReadingView: View {
    @ObservedObject var session: Session
    @ObservedObject var speech: SpeechEngine
    @ObservedObject private var ear = TilawaEar.shared
    let voice: Voice
    let item: TextItem
    /// Set when a narration is recited rather than one of the texts.
    var hadith: Hadith? = nil
    /// Bumped when a test is closed: it may have changed the weak words.
    let refresh: Int
    /// «اختبرني» on this text, or on some of its segments.
    let onTest: (ClosedRange<Int>?) -> Void
    /// An iPad or an open folding phone.
    var wide = false
    let onBack: () -> Void

    @AppStorage("listHidden") private var listHidden = true
    /// One large page rather than two side by side.
    @AppStorage("onePage") private var onePage = false
    /// The pair of pages in sight.
    @State private var spread = 0
    private var twoPages: Bool { wide && listHidden && !onePage && asPages }

    @Environment(\.accessibilityDifferentiateWithoutColor) private var noColor
    @State private var hint = false
    @State private var peek = false
    @State private var tracker = ScrollTracker()
    /// Segments loaded when reading a range or reviewing mistakes; nil = the whole text.
    @State private var segs: Set<Int>? = nil
    @State private var scopeLabel: String? = nil
    @State private var range: (Int, Int)? = nil
    @State private var showRange = false
    /// A picture of the text as it was, over it while it takes another shape underneath.
    @State private var cover: UIImage?
    /// The text is on its way to another place.
    @State private var jumping = false
    /// The lesser tools are open above the bar.
    @State private var tools = false
    @AppStorage(Tour.readingKey) private var toured = false
    @AppStorage("strict") private var strict = false
    /// Test asked for from the range sheet, opened once the sheet has closed.
    @State private var testRange: ClosedRange<Int>?
    @State private var showResult = false
    @State private var reporting: ReportTarget?
    @State private var suggesting = false
    @State private var highlightWeak = Progress.highlightWeak
    @State private var weakSet: Set<Int> = []
    @State private var chronicSet: Set<Int> = []
    @State private var fullCount = 0
    @AppStorage(Pref.fontSize) private var fontSize = 27.0
    @State private var sharing: SharedPicture?
    /// The size when two fingers came down, while they are pinching the text.
    @State private var pinchFrom: Double?
    @AppStorage(Pref.tashkeel) private var tashkeel = true
    @AppStorage(Pref.quranFont) private var quranFont = "khatt"
    @ObservedObject private var fonts = MushafFonts.shared
    @AppStorage(Pref.haptics) private var haptics = true
    @AppStorage(Pref.reveal) private var reveal = "word"
    @AppStorage(Pref.joined) private var joined = false
    /// The Qur'an as the pages of the mushaf, line for line.
    @AppStorage("quranPages") private var paged = false
    @State private var pageWidth: CGFloat = 0
    /// A poem keeps one shape from its first verse to its last: halves side by side only where
    /// its widest verse fits so, else every verse's second half under its first.
    @State private var poemSide = false
    /// Poetry: a verse to a row, its two halves side by side where they fit.
    private var isPoem: Bool { (item.cat == "الرثاء والشعر" || item.cat == "الشعر الشعبي") && hadith == nil }
    private var asPages: Bool { paged && hadith == nil && item.marks != nil && Mushaf.ready }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            // (Two pages: the counts move into the header, and the pages get their row.)
            if !twoPages { badges }
            // The text passes under the floating bar.
            Group { if twoPages { spreadArea } else { textArea } }.safeAreaInset(edge: .bottom, spacing: 0) { bottom }
        }
        .frame(maxWidth: twoPages ? .infinity : Theme.readableWidth).frame(maxWidth: .infinity)
        .background(Theme.bg.ignoresSafeArea())
        .foregroundColor(Theme.ink)
        .tour(Config.tour(Tour.reading), key: Tour.readingKey, active: hadith == nil && UserDefaults.standard.string(forKey: "openText") == nil)
        .onChange(of: session.pos) { p in
            // A screen sliding away can still see the next text load: only save for this text.
            if segs == nil, hadith == nil, session.title == item.title {
                Progress.save(item.title, pos: p, total: session.words.count)
            }
        }
        .onChange(of: session.finished) { f in
            guard f, session.title == item.title else { return }
            // (The text is read to its end: nothing is left to listen for.)
            speech.stop()
            saveWeak()
            // Known by heart: to the end, covered, and without uncovering a word.
            if hadith != nil, segs == nil, !peek, !session.words.contains(where: \.revealed) {
                Progress.markDone(item.title)
                HadithStore.recited(item.title, right: true)
            }
            showResult = true
        }
        .onChange(of: highlightWeak) { Progress.highlightWeak = $0 }
        .onChange(of: session.errs) { [old = session.errs] new in
            if new > old { Tone.error(haptics: haptics) }
        }
        .onAppear {
            // Shown at first, to learn it by heart; covered once reciting it has begun (`Pref.openShown`).
            if hadith == nil {
                let mode = UserDefaults.standard.string(forKey: Pref.openShown) ?? "auto"
                peek = mode == "shown" || (mode == "auto" && Progress.pos(item.title) == 0 && !Progress.done(item.title))
            }
            weakSet = Progress.weak(item.title); chronicSet = Progress.chronic(item.title)
            fullCount = item.lines.reduce(0) { $0 + AR.wordCount($1, quran: item.shown != nil) }
        }
        .onChange(of: refresh) { _ in weakSet = Progress.weak(item.title); chronicSet = Progress.chronic(item.title) }
        .sheet(isPresented: $showRange, onDismiss: {
            if let r = testRange { testRange = nil; test(r) }
        }) {
            RangeSheet(item: item, savedPos: Progress.done(item.title) ? 0 : Progress.pos(item.title),
                       total: fullCount, current: range, highlightWeak: $highlightWeak,
                       weak: weakSet.union(chronicSet).count, chronic: chronicSet.count,
                       onForget: { Progress.forget(item.title); weakSet = []; chronicSet = [] },
                       onRange: { a, b in
                           range = (a, b)
                           start(Set(a...b), label: a == b ? "مقطع \(arNum(a + 1))" : "مقاطع \(arNum(a + 1))–\(arNum(b + 1))")
                       },
                       onTest: { testRange = $0 },
                       onResume: { start(nil, label: nil); session.restore(Progress.pos(item.title)) },
                       onFull: { start(nil, label: nil); Progress.save(item.title, pos: 0, total: fullCount) },
                       onClear: {
                           Progress.clear(item.title)
                           if segs == nil { speech.stop(); session.resetProgress() }
                       })
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $reporting) { ReportView(target: $0) }
        .sheet(isPresented: $suggesting) { SuggestView() }
        .sheet(item: $sharing) { ShareSheet(items: [$0.image]).presentationDetents([.medium, .large]) }
        // Following along with the open text, a word the recogniser missed mustn't hold it up.
        .sheet(isPresented: $showResult) {
            ResultView(session: session, voice: voice, title: item.title, other: hadith == nil ? "نص آخر" : "رواية أخرى",
                       onListen: { speech.stop() },
                       onForgive: { saveWeak() },
                       onReview: { list in
                           saveWeak()
                           range = nil
                           start(Set(list), label: "مراجعة الأخطاء")
                       },
                       onAgain: {
                           saveWeak()
                           speech.stop()
                           session.resetProgress()
                       },
                       onOther: { leave() })
        }
    }

    // MARK: scope

    private func start(_ s: Set<Int>?, label: String?) {
        saveWeak()
        speech.stop()
        session.load(item, segs: s)
        segs = s
        scopeLabel = label
        if s == nil { range = nil }
    }

    private func saveWeak() {
        Progress.recordWeak(session, covered: !peek)
        weakSet = Progress.weak(item.title); chronicSet = Progress.chronic(item.title)
    }

    private func test(_ r: ClosedRange<Int>?) {
        speech.stop()
        saveWeak()
        onTest(r)
    }

    private func leave() {
        speech.stop()
        saveWeak()
        if segs != nil {
            // Back on the list, the text opens again where the whole reading was left.
            session.load(item)
            session.restore(Progress.done(item.title) ? 0 : Progress.pos(item.title))
        }
        onBack()
    }

    // MARK: top

    private var progress: Double {
        session.words.isEmpty ? 0 : Double(session.pos) / Double(session.words.count)
    }

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button { leave() } label: {
                    Image(systemName: "chevron.backward")
                        .font(.ui(17, weight: .semibold))
                        .foregroundColor(Theme.soft)
                        .frame(width: 44, height: 44)
                        .glass(Circle())
                }
                .accessibilityLabel("رجوع")
                TitleText(item.title, 18, ui: .bold)
                    .padding(.horizontal, 16).frame(height: 44).glass(Capsule())
                if twoPages { badges } else { Spacer(minLength: 0) }
                HStack(spacing: 10) {
                    if wide {
                        headButton("sidebar.right", on: !listHidden, label: listHidden ? "أظهر القائمة" : "أخف القائمة") {
                            listHidden.toggle()
                        }
                    }
                    if wide, listHidden, asPages {
                        headButton(onePage ? "rectangle.split.2x1" : "doc.text", on: false, label: onePage ? "صفحتين" : "صفحة واحدة كبيرة") {
                            onePage.toggle()
                        }
                    }
                    if hadith == nil, item.marks != nil, Mushaf.ready {
                        Button { change { paged.toggle() } } label: {
                            Image(systemName: paged ? "book.fill" : "book")
                                .font(.ui(16, weight: .semibold)).foregroundColor(paged ? Theme.teal : Theme.soft)
                                .frame(width: 44, height: 44).glass(Circle())
                        }
                        .accessibilityLabel(paged ? "اعرض الآيات متتابعة" : "اعرض صفحات المصحف")
                    }
                    if hadith == nil, !asPages, !isPoem {
                        Button {
                            change { joined.toggle() }
                        } label: {
                            Image(systemName: joined ? "text.justify.right" : "list.bullet")
                                .font(.ui(16, weight: .semibold)).foregroundColor(joined ? Theme.teal : Theme.soft)
                                .frame(width: 44, height: 44).glass(Circle())
                        }
                        .accessibilityLabel(joined ? "اعرض كل مقطع وحده" : "اجعل الأسطر متصلة")
                    }
                }
                .tourTarget("view")
                Menu {
                    Button { showResult = true } label: { Label("مراجعة القراءة", systemImage: "checklist") }
                    if let h = hadith {
                        Button { sharing = SharedPicture(h) } label: { Label("مشاركة الرواية", systemImage: "square.and.arrow.up") }
                    }
                    if hadith == nil, Config.on("quiz") {
                        Button { test(range.map { $0.0...$0.1 }) } label: { Label("اختبرني في هذا النص", systemImage: "questionmark.circle") }
                    }
                    if Config.on("reports") { Button { suggesting = true } label: { Label("اقتراح أو مشكلة", systemImage: "bubble.left") } }
                } label: {
                    Image(systemName: "ellipsis").font(.ui(17, weight: .semibold)).foregroundColor(Theme.soft)
                        .frame(width: 44, height: 44).glass(Circle())
                }
                .accessibilityLabel("خيارات")
                .tourTarget("menu")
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

    private func headButton(_ icon: String, on: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.ui(16, weight: .semibold)).foregroundColor(on ? Theme.teal : Theme.soft)
                .frame(width: 44, height: 44).glass(Circle())
        }
        .accessibilityLabel(label)
    }

    private var badges: some View {
        HStack(spacing: 6) {
            badge("أخطاء \(arNum(session.errs))", fg: Theme.red, bg: Theme.redBg)
            if session.missedCount > 0 {
                badge("لم تُسمع \(arNum(session.missedCount))", fg: Theme.orange, bg: Theme.orangeBg)
            }
            if let a = session.accuracy {
                badge("دقة \(arNum(a))٪", fg: Theme.tealSoft, bg: Theme.tealBg)
            }
            Spacer(minLength: 0)
            if let l = scopeLabel {
                Text(l).font(.ui(12.5, weight: .semibold)).foregroundColor(Theme.weakInk)
                    .lineLimit(1)
            }
            Text("\(arNum(session.pos))/\(arNum(session.words.count))")
                .font(.ui(13, weight: .medium))
                .foregroundColor(Theme.sub)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func badge(_ t: String, fg: Color, bg: Color) -> some View {
        Text(t)
            .font(.ui(12.5, weight: .semibold))
            .foregroundColor(fg)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 9).fill(bg))
    }

    // MARK: text

    private var segments: [(String, [Int])] {
        var out: [(String, [Int])] = []
        var lastSeg = -1
        for w in session.words {
            if w.seg == lastSeg {
                out[out.count - 1].1.append(w.id)
            } else {
                out.append(("seg\(w.seg)", [w.id]))
                lastSeg = w.seg
            }
        }
        return out
    }

    /// With «الجملة كاملة», the segment being read stays covered until it is finished.
    private var holdSeg: Int? {
        guard reveal == "sentence", session.pos < session.words.count else { return nil }
        return session.words[session.pos].seg
    }

    private var textArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Lazy: a long du'a (over a thousand words) would otherwise lay out every
                // word before the screen appears.
                LazyVStack(alignment: .trailing, spacing: asPages ? 2 : 14) {
                    // Segment ids are strings: an Int id would clash with the word ids that
                    // scrollTo looks for, and the view would jump to segment N, not word N.
                    if let h = hadith {
                        Text(verbatim: h.by).font(.ui(15, weight: .semibold)).foregroundColor(Theme.teal)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if asPages {
                        ForEach(pageRows) { row in pageRow(row, width: pageWidth) }
                    } else if isPoem {
                        let segs = segments
                        poemProbe(segs)
                        // A verse goes by its first half's id, never by its number: verse 30 was taken for word 30.
                        ForEach(stride(from: 0, to: segs.count, by: 2).map { (segs[$0], $0 + 1 < segs.count ? segs[$0 + 1] : nil) }, id: \.0.0) { v in
                            verse(v.0, v.1)
                        }
                    } else if joined && hadith == nil {
                        if item.marks != nil, pageWidth > 36 {
                            ForEach(mushafLines(pageWidth - 36)) { c in lineChunk(c) }
                        } else {
                            ForEach(paragraphs, id: \.0) { p in paragraph(p.1) }
                        }
                    } else {
                        ForEach(segments, id: \.0) { seg in
                            segment(seg.1)
                        }
                    }
                    if let src = hadith?.src ?? item.src {
                        Text(verbatim: src).font(.ui(13)).foregroundColor(Theme.sub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .opacity(jumping ? 0 : 1)
            }
            .coordinateSpace(name: "scroll")
            // Two fingers make the text larger or smaller, and the words wrap again to fit.
            .simultaneousGesture(MagnificationGesture()
                .onChanged { scale in
                    let from = pinchFrom ?? fontSize
                    pinchFrom = from
                    let size = min(max((from * Double(scale)).rounded(), Pref.fontRange.lowerBound), Pref.fontRange.upperBound)
                    if size != fontSize { fontSize = size }
                }
                .onEnded { _ in pinchFrom = nil })
            .background {
                GeometryReader { g in
                    Color.clear
                        .onAppear { tracker.viewportHeight = g.size.height; pageWidth = g.size.width }
                        .onChange(of: g.size.height) { h in tracker.viewportHeight = h }
                        .onChange(of: g.size.width) { w in pageWidth = w }
                    Color.clear
                        .onAppear { tracker.frame = g.frame(in: .global) }
                        .onChange(of: g.frame(in: .global)) { tracker.frame = $0 }
                }
            }
            .onPreferenceChange(CursorFrameKey.self) { f in tracker.cursorFrame = f }
            .onChange(of: session.cursor) { c in
                // Wait for the new layout, then scroll only if the cursor left the
                // comfortable reading zone, so the text stays still while reading a page.
                DispatchQueue.main.async { followCursor(c, proxy: proxy) }
            }
            .onPreferenceChange(SegTopKey.self) { tracker.segTops = $0 }
            .onAppear {
                tracker.followed = session.cursor
                if cover != nil { settle(proxy); return }
                if asPages { wantFonts(near: session.cursor) }
                // At its beginning the text is already in place. Further in, it comes in unseen and
                // shows once at the reader's place, rather than showing, dimming and showing again.
                guard session.cursor > 0 else { return }
                jumping = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { jump(to: session.cursor, proxy: proxy) }
            }
            // Lines joined or apart, or pages: laid out anew from its beginning, then taken to what the reader was
            // looking at. (Changed in place, the old lengths misled it: it landed surahs away.)
            .id("\(paged)\(joined)")
        }
        .overlay(alignment: .top) {
            if let c = cover { Image(uiImage: c).allowsHitTesting(false).accessibilityHidden(true).transition(.opacity) }
        }
    }

    /// «الأسطر متصلة»: segments run on in one paragraph, broken only where a segment has a note
    /// or a surah begins, and every so often in a long text so it is still laid out a part at a time.
    private var paragraphs: [(String, [[Int]])] {
        var out: [(String, [[Int]])] = []
        var words = 0
        for (key, ids) in segments {
            let si = ids.first.map { session.words[$0].seg } ?? -1
            let note = item.notes.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? ""
            let head = item.heads.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? ""
            // A surah's basmala stands on its own, in the middle, as in the mushaf; the ayah after it starts afresh.
            let afterBasmala = out.last.map { $0.1.count == 1 && isBasmala($0.1[0]) } ?? false
            if out.isEmpty || !note.isEmpty || !head.isEmpty || words >= 120 || isBasmala(ids) || afterBasmala {
                // Not the segment's own id: the view would be taken for that segment's.
                out.append(("p·" + key, [ids])); words = 0
            } else {
                out[out.count - 1].1.append(ids)
            }
            words += ids.count
        }
        return out
    }

    // MARK: the Qur'an with its lines joined

    /// A part of a long surah, laid out at once: whole lines, so that where one part ends and the next
    /// begins does not show. A line is word ids, and an ayah's number as its negative.
    private struct LineChunk: Identifiable {
        let id: String
        /// The first word of what opens here: a surah's name or a note stands over it.
        var first: Int
        /// The part before it ran on to here.
        var runsOn = false
        var basmala: [Int] = []
        var lines: [[Int]] = []
        /// The last line is where the text stops (a surah's end): left as long as it is.
        var ends = true
    }

    private func mushafLines(_ width: CGFloat) -> [LineChunk] {
        let name = quranFont == "amiri" ? "AmiriQuran-Regular" : quranFont == "hafs" ? "KFGQPCHAFSUthmanicScript-Regula" : "DigitalKhattNewMadina-Regular"
        let font = UIFont(name: name, size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)
        func wide(_ i: Int) -> CGFloat {
            if i < 0 { return (fontSize * 1.18).rounded() }
            let key = "\(i) \(name) \(fontSize) \(tashkeel) \(item.title)"
            if let w = tracker.lineWidths[key] { return w }
            var s = session.words[i].display(amiri: quranFont == "amiri")
            if !tashkeel { s = AR.stripDiacritics(s) }
            let w = (s as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 4
            tracker.lineWidths[key] = w
            return w
        }
        var out: [LineChunk] = [], run: [Int] = [], first = 0, key = "", basmalaIds: [Int] = []
        /// What has gathered since the last break, cut into lines, a few lines to a part.
        func flush() {
            var lines: [[Int]] = [], line: [Int] = [], x: CGFloat = 0
            for i in run {
                let w = wide(i)
                if !line.isEmpty && x + w > width { lines.append(line); line = []; x = 0 }
                line.append(i); x += w + 7
            }
            if !line.isEmpty { lines.append(line) }
            for k in stride(from: 0, to: lines.count, by: 8) {
                let part = Array(lines[k..<min(k + 8, lines.count)])
                out.append(LineChunk(id: "l·\(key)·\(k)", first: k == 0 ? first : part[0][0], runsOn: k > 0,
                                     lines: part, ends: k + 8 >= lines.count))
            }
            run = []
        }
        for (k, ids) in segments {
            let si = ids.first.map { session.words[$0].seg } ?? -1
            let note = item.notes.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? ""
            let head = item.heads.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? ""
            if !note.isEmpty || !head.isEmpty || isBasmala(ids) { flush() }
            if isBasmala(ids) {
                basmalaIds = ids
                out.append(LineChunk(id: "l·" + k, first: ids[0], basmala: ids))
                continue
            }
            if run.isEmpty { first = ids.first ?? 0; key = k }
            run += ids.filter { !session.words[$0].glue }
            if let mark = item.marks.flatMap({ si >= 0 && si < $0.count ? $0[si] : nil }), mark > 0 { run.append(-mark) }
        }
        flush()
        return out
    }

    private func lineChunk(_ c: LineChunk) -> some View {
        let si = c.first >= 0 ? session.words[c.first].seg : -1
        // (Over the first of its lines only, and only where a surah or a note begins.)
        let opens = !c.runsOn && c.first >= 0 && (c.first == 0 || session.words[c.first - 1].seg != si)
        let head = opens ? item.heads.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? "" : ""
        let note = opens ? item.notes.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? "" : ""
        return VStack(spacing: 12) {
            if !head.isEmpty { SurahHead(title: head) }
            if !note.isEmpty { LineNote(text: note) }
            if !c.basmala.isEmpty { basmala(c.basmala) } else {
                VStack(spacing: 2) {
                    ForEach(Array(c.lines.enumerated()), id: \.element) { n, line in
                        FlowLayout(spacing: 7, full: !(c.ends && n == c.lines.count - 1)) {
                            ForEach(line, id: \.self) { i in
                                if i < 0 { AyahMark(n: -i, size: fontSize) }
                                else { wordView(i).id(i).segTop(i == 0 || session.words[i - 1].seg != session.words[i].seg || i == tracker.kept ? i : nil) }
                            }
                        }
                    }
                }
            }
        }
        // (Run on from the part before: as close to it as one line is to the next.)
        .padding(.top, c.runsOn ? -12 : 0)
    }

    // MARK: pages of the mushaf

    /// A row of a page: a surah's name, its basmala, or a line of the mushaf (word ids, and an
    /// ayah's number as its negative where the ayah ends).
    private struct PageRow: Identifiable {
        let id: String
        var head = ""
        var basmala = false
        var ids: [Int] = []
        var items: [Int] = []
        /// The row that closes a page: its number.
        var number = 0
        /// A line's page, and its items' glyphs in that page's font ("" where there is none).
        var page = 0
        var codes: [String] = []
    }

    /// The words as the mushaf's pages and lines. A surah's name and basmala go on the page of
    /// the ayah after them.
    private var pages: [(String, Int, [PageRow])] {
        let surahs = Catalog.quran().prefix(114).map(\.title)
        var out: [(String, Int, [PageRow])] = []
        // Each line's surah: the one named at or before it (a juz' names them; a surah is itself).
        // By line, not by what is loaded: a range may leave out the line that carries the name.
        var named = (surahs.firstIndex(of: item.title) ?? 0) + 1
        let surahOf: [Int] = item.lines.indices.map { i in
            if let h = item.heads, i < h.count, !h[i].isEmpty, let k = surahs.firstIndex(of: h[i]) { named = k + 1 }
            return named
        }
        var waiting: [PageRow] = [], line = -1
        for (key, ids) in segments {
            let si = ids.first.map { session.words[$0].seg } ?? -1
            let mark = item.marks.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? 0
            let head = item.heads.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? ""
            let surah = si >= 0 && si < surahOf.count ? surahOf[si] : named
            if !head.isEmpty { waiting.append(PageRow(id: "h·" + key, head: head)) }
            else if item.heads == nil, si == 0 { waiting.append(PageRow(id: "h·" + key, head: item.title)) }
            if mark == 0 { waiting.append(PageRow(id: "b·" + key, basmala: true, ids: ids)); continue }
            let shown = ids.filter { !session.words[$0].glue }
            let places = Mushaf.places(surah: surah, ayah: mark, count: shown.count) ?? Array(repeating: max(line, (out.last?.1 ?? 1) * 16), count: shown.count)
            let glyphs = Mushaf.glyphs(surah: surah, ayah: mark, count: shown.count)
            for (k, id) in shown.enumerated() {
                let at = places[k]
                if out.isEmpty || out[out.count - 1].1 != at / 16 { out.append(("pg·\(at / 16)", at / 16, [])); line = -1 }
                if !waiting.isEmpty { out[out.count - 1].2 += waiting; waiting = []; line = -1 }
                if at != line { out[out.count - 1].2.append(PageRow(id: "l·\(at)·\(id)", page: at / 16)); line = at }
                let r = out[out.count - 1].2.count - 1
                out[out.count - 1].2[r].ids.append(id)
                out[out.count - 1].2[r].items.append(id)
                out[out.count - 1].2[r].codes.append(glyphs?[k] ?? "")
                // The words written together with this one go with it.
                var j = id + 1
                while j < session.words.count, session.words[j].glue { out[out.count - 1].2[r].ids.append(j); j += 1 }
            }
            // (Its number has no room after the last word in places: it opens the next line.)
            if let at = places.last, at == line, Mushaf.signIsNext(surah: surah, ayah: mark) {
                line = at + 1
                out[out.count - 1].2.append(PageRow(id: "l·\(line)·n\(mark)", page: line / 16))
            }
            if let r = out.last?.2.indices.last {
                out[out.count - 1].2[r].items.append(-mark)
                out[out.count - 1].2[r].codes.append(glyphs?.last ?? "")
            }
        }
        return out
    }

    /// The pages' rows one after another, each page closed by its number: a row at a time is
    /// laid out as the reader scrolls, not a whole page of fifteen lines at once.
    private var pageRows: [PageRow] {
        pages.flatMap { $0.2 + [PageRow(id: $0.0, number: $0.1)] }
    }

    /// Two pages side by side as an open book, the odd one on the right; a swipe turns them.
    // shortcut: its own few lines rather than a TabView, whose paging misbehaves right to left.
    private var spreadArea: some View {
        let spreads = Dictionary(grouping: pages) { ($0.1 - 1) / 2 }.sorted { $0.key < $1.key }.map { $0.value.sorted { $0.1 % 2 > $1.1 % 2 } }
        let at = min(spread, max(spreads.count - 1, 0))
        func holding(_ c: Int) -> Int? { spreads.firstIndex { $0.contains { $0.2.contains { $0.ids.contains(onScreen(c)) } } } }
        return GeometryReader { g in
            // As wide as half the screen, and no wider than lets fifteen lines stand in its height.
            let width = max(1, min(g.size.width / 2, g.size.height / 27 * 14.6 + 36))
            HStack(alignment: .top, spacing: 0) {
                ForEach(spreads.isEmpty ? [] : spreads[at], id: \.0) { page in
                    let rows = VStack(spacing: 2) {
                        ForEach(page.2 + [PageRow(id: page.0, number: page.1)]) { pageRow($0, width: width) }
                    }
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    // Still, unless it is taller than the screen: a page that moved up and down took the swipe.
                    ViewThatFits(in: .vertical) {
                        rows
                        ScrollView(showsIndicators: false) { rows }
                    }
                    .frame(width: width)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .overlay { if !spreads.isEmpty, spreads[at].count > 1 { Rectangle().fill(Theme.line).frame(width: 1).padding(.vertical, 8) } }
            .contentShape(Rectangle())
            // (As a book is turned in Arabic: drawn to the right for the next pages.)
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { v in
                guard abs(v.translation.width) > abs(v.translation.height) else { return }
                spread = min(max(at + (v.translation.width > 0 ? 1 : -1), 0), max(spreads.count - 1, 0))
                fonts.load(spreads[spread].map(\.1))
            })
            .accessibilityScrollAction { edge in
                spread = min(max(at + (edge == .leading || edge == .top ? -1 : 1), 0), max(spreads.count - 1, 0))
                fonts.load(spreads[spread].map(\.1))
            }
        }
        .onAppear {
            // (What was kept of the single column is out of date once two pages have been read.)
            cover = nil; tracker.segTops = [:]; tracker.kept = nil
            wantFonts(near: session.cursor); spread = holding(session.cursor) ?? 0
        }
        .onChange(of: session.cursor) { c in if let n = holding(c) { spread = n } }
    }

    @ViewBuilder private func pageRow(_ row: PageRow, width: CGFloat) -> some View {
        // A size at which a line of the mushaf fits the width; a line still too wide is drawn smaller.
        let size = max(11, min(fontSize, (width - 36) / 17.5))
        if row.number > 0 {
            VStack(spacing: twoPages ? 1 : 4) {
                Text(arNum(row.number)).font(.ui(12, weight: .semibold)).foregroundColor(Theme.sub)
                    .padding(.top, twoPages ? 0 : 8).accessibilityLabel("الصفحة \(arNum(row.number))")
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            .frame(maxWidth: .infinity).padding(.bottom, twoPages ? 0 : 10)
        } else if !row.head.isEmpty { SurahHead(title: row.head, framed: true).padding(.vertical, 4) }
        else if row.basmala { basmala(row.ids, size: size * 1.05) }
        else if fonts.ready.contains(row.page), !row.codes.contains("") {
            // In the page's own font every full line is about as wide as every other (14 to 15 times the
            // size): the size that makes that the width of the screen. A short line stays in the middle.
            glyphLine(row, size: (width - 36) / max(14.6, glyphWidth(row))).frame(maxWidth: .infinity)
        }
        else { pageLine(row, size: size * fit(row, size: size, width: width)).frame(maxWidth: .infinity).onAppear { fonts.want(row.page) } }
    }

    /// A line in its page's font, as printed: the words one against the next, each ayah's sign after it.
    private func glyphLine(_ row: PageRow, size: CGFloat) -> some View {
        let font = MushafFonts.name(row.page)
        return HStack(spacing: 0) {
            ForEach(Array(row.items.enumerated()), id: \.element) { k, it in
                if it < 0 {
                    Text(verbatim: row.codes[k]).font(.custom(font, fixedSize: size)).foregroundColor(Theme.ink)
                        .fixedSize().frame(height: (size * 1.6).rounded())
                        .accessibilityLabel("آية \(arNum(-it))")
                } else { wordView(it, size: size, glyph: row.codes[k], glyphFont: font).id(it).segTop(it == row.ids.first || it == tracker.kept ? it : nil) }
            }
        }
        .fixedSize()
    }

    /// A line's width in its page's font, at size 1.
    private func glyphWidth(_ row: PageRow) -> CGFloat {
        let key = "glyphs·" + row.id
        if let w = tracker.lineWidths[key] { return w }
        guard let font = UIFont(name: MushafFonts.name(row.page), size: 100) else { return 0 }
        let w = row.codes.reduce(CGFloat(0)) { $0 + ($1 as NSString).size(withAttributes: [.font: font]).width } / 100
        tracker.lineWidths[key] = w
        return w
    }

    /// The fonts of the text's pages: at once for those around word `w`, the rest behind the reader's back.
    private func wantFonts(near w: Int) {
        let all = pages
        let at = all.firstIndex { $0.2.contains { $0.ids.contains(w) } } ?? 0
        fonts.load(all[max(0, at - 1)..<min(all.count, at + 3)].map(\.1))
        let rest = (all[at...] + all[..<at]).map(\.1)
        DispatchQueue.main.async { rest.forEach(fonts.want) }
    }

    /// How much smaller a line must be drawn to fit the width: measured once, not tried on screen.
    private func fit(_ row: PageRow, size: CGFloat, width: CGFloat) -> CGFloat {
        let key = row.id + quranFont
        let natural: CGFloat
        if let w = tracker.lineWidths[key] { natural = w } else {
            let name = quranFont == "amiri" ? "AmiriQuran-Regular" : quranFont == "hafs" ? "KFGQPCHAFSUthmanicScript-Regula" : "DigitalKhattNewMadina-Regular"
            let font = UIFont(name: name, size: 100) ?? UIFont.systemFont(ofSize: 100)
            // (At size 100: a word and its margins, an ayah's sign, and the least gap between them.)
            natural = row.items.reduce(CGFloat(0)) { sum, it in
                sum + 3 * 100 / max(size, 1) + (it < 0 ? 118
                    : (session.words[it].display(amiri: quranFont == "amiri") as NSString).size(withAttributes: [.font: font]).width + 4 * 100 / max(size, 1))
            }
            tracker.lineWidths[key] = natural
        }
        return min(1, max(0.5, (width - 36) * 100 / (max(natural, 1) * size)))
    }

    /// A line of the mushaf: its words spread from edge to edge. The few words of a line cut
    /// short (where the part read begins or ends) stay together in the middle.
    private func pageLine(_ row: PageRow, size: CGFloat) -> some View {
        let spread = row.items.count > 4
        return HStack(spacing: spread ? 0 : 7) {
            ForEach(Array(row.items.enumerated()), id: \.element) { k, it in
                if k > 0, spread { Spacer(minLength: 3) }
                if it < 0 { AyahMark(n: -it, size: size) } else { wordView(it, size: size).id(it).segTop(it == row.ids.first || it == tracker.kept ? it : nil) }
            }
        }
        .frame(maxWidth: spread ? .infinity : nil)
        .fixedSize(horizontal: !spread, vertical: false)
    }

    /// The basmala at the head of a surah (not al-Fatiha's, which is its first ayah, numbered).
    private func isBasmala(_ ids: [Int]) -> Bool {
        guard let marks = item.marks, let f = ids.first else { return false }
        let si = session.words[f].seg
        return si >= 0 && si < marks.count && marks[si] == 0
    }

    /// The basmala as the mushaf draws it at the head of a surah: one piece of calligraphy, always
    /// in sight. It is still read like any line, and takes the colour of how it was read.
    private func basmala(_ ids: [Int], size: CGFloat? = nil) -> some View {
        let ws = ids.map { session.words[$0] }
        let at = ids.contains(session.cursor)
        let tint: Color = ws.contains { $0.wrong || $0.state == .bad } ? Theme.red
            : ws.contains { $0.state == .missed } ? Theme.gold
            : at ? Theme.teal : Theme.ink
        return Text("\u{FDFD}")
            .font(.custom("Amiri-Regular", fixedSize: (size ?? fontSize) * 1.15))
            .foregroundColor(tint)
            .lineLimit(1).minimumScaleFactor(0.4)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            // The places the screen scrolls to are its words'.
            .background(HStack(spacing: 0) { ForEach(ids, id: \.self) { Color.clear.frame(width: 1, height: 1).id($0) } })
            .background(GeometryReader { g in
                Color.clear.preference(key: CursorFrameKey.self, value: at ? CursorFrame(word: session.cursor, rect: g.frame(in: .named("scroll"))) : nil)
            })
            .accessibilityLabel("بسم الله الرحمن الرحيم")
    }

    private func paragraph(_ segs: [[Int]]) -> some View {
        let first = segs.first?.first.map { session.words[$0].seg } ?? -1
        let head = item.heads.flatMap { first >= 0 && first < $0.count ? $0[first] : nil } ?? ""
        let note = item.notes.flatMap { first >= 0 && first < $0.count ? $0[first] : nil } ?? ""
        return VStack(spacing: 12) {
            if !head.isEmpty { SurahHead(title: head) }
            if !note.isEmpty { LineNote(text: note) }
            if segs.count == 1, isBasmala(segs[0]) { basmala(segs[0]) } else {
            FlowLayout(spacing: 7, lineSpacing: item.marks == nil ? fontSize * 0.42 : 2) {
                ForEach(segs, id: \.self) { ids in
                    let si = ids.first.map { session.words[$0].seg } ?? -1
                    let mark = item.marks.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? 0
                    // Where each segment starts, small and faint, so «النطاق» can still be found;
                    // the Qur'an has its ayah numbers instead.
                    if item.marks == nil { SegMark(n: si + 1) }
                    ForEach(ids.filter { !session.words[$0].glue }, id: \.self) { i in wordView(i).id(i).segTop(i == ids.first || i == tracker.kept ? i : nil) }
                    if mark > 0 { AyahMark(n: mark, size: fontSize) }
                }
            }
            }
        }
    }

    private func halfWords(_ h: (String, [Int])) -> [Int] { h.1.filter { !session.words[$0].glue } }

    /// Unseen, and as wide as the verses: the poem's widest verses on one row, to learn whether they fit.
    private func poemProbe(_ segs: [(String, [Int])]) -> some View {
        let verses = stride(from: 0, to: segs.count, by: 2).map { k in halfWords(segs[k]) + (k + 1 < segs.count ? halfWords(segs[k + 1]) : []) }
        // (Letters stand in for width when choosing which to try: the three longest are measured.)
        let widest = verses.sorted { a, b in
            a.reduce(0) { $0 + session.words[$1].display.count } > b.reduce(0) { $0 + session.words[$1].display.count }
        }.prefix(3)
        return ViewThatFits(in: .horizontal) {
            ZStack {
                // (Ids of their own, or a scroll to one of these words could come here.)
                ForEach(Array(widest.enumerated()), id: \.offset.probeID) { _, v in
                    HStack(spacing: 7) { ForEach(v, id: \.probeID) { wordView($0) } }.padding(.trailing, 36 - 7).fixedSize()
                }
            }
            .preference(key: PoemSideKey.self, value: true)
            Color.clear.preference(key: PoemSideKey.self, value: false)
        }
        .frame(maxWidth: 640).frame(maxWidth: .infinity).frame(height: 0).clipped().hidden()
        .accessibilityHidden(true)
        .onPreferenceChange(PoemSideKey.self) { poemSide = $0 }
    }

    /// A verse, in the poem's one shape: its halves facing each other at the two edges, or both
    /// in the middle with the second under the first.
    private func verse(_ a: (String, [Int]), _ b: (String, [Int])?) -> some View {
        let si = a.1.first.map { session.words[$0].seg } ?? -1
        let note = item.notes.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? ""
        func half(_ h: (String, [Int])) -> some View {
            Group {
                if poemSide {
                    HStack(spacing: 7) { ForEach(halfWords(h), id: \.self) { wordView($0).id($0) } }.fixedSize()
                } else {
                    FlowLayout(spacing: 7, lineSpacing: 2, centered: true) { ForEach(halfWords(h), id: \.self) { wordView($0).id($0) } }
                }
            }
        }
        return VStack(spacing: 12) {
            if !note.isEmpty { LineNote(text: note) }
            Group {
                if poemSide {
                    HStack(spacing: 0) {
                        half(a)
                        Spacer(minLength: 36)
                        if let b { half(b) }
                    }
                } else {
                    VStack(spacing: 0) {
                        half(a)
                        if let b { half(b) }
                    }
                }
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .padding(.bottom, poemSide ? 4 : 18)
    }

    private func segment(_ ids: [Int]) -> some View {
        let si = ids.first.map { session.words[$0].seg } ?? -1
        let mark = item.marks.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? 0
        let head = item.heads.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? ""
        let note = item.notes.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? ""
        return VStack(spacing: 12) {
            if !head.isEmpty { SurahHead(title: head) }
            if !note.isEmpty { LineNote(text: note) }
            if isBasmala(ids) { basmala(ids) } else {
            FlowLayout(spacing: 7, lineSpacing: item.marks == nil ? fontSize * 0.42 : 2) {
                if item.marks == nil && hadith == nil { SegMark(n: si + 1) }
                ForEach(ids.filter { !session.words[$0].glue }, id: \.self) { i in wordView(i).id(i).segTop(i == ids.first || i == tracker.kept ? i : nil) }
                // The ayah's number, as in the mushaf: always shown, never read.
                if mark > 0 { AyahMark(n: mark, size: fontSize) }
            }
            .background {
                if peek, ids.contains(session.cursor) {
                    RoundedRectangle(cornerRadius: 12).fill(Theme.band).padding(.horizontal, -10).padding(.vertical, -3)
                }
            }
            }
        }
    }

    private func wordView(_ i: Int, size: CGFloat? = nil, glyph: String? = nil, glyphFont: String = "") -> some View {
        var w = session.words[i]
        // A word written together with this one on screen: shown as one, covered until both
        // are read, and marked as the next word while either is.
        var cursor = i == session.cursor
        var j = i + 1
        while j < session.words.count, session.words[j].glue {
            let g = session.words[j]
            cursor = cursor || j == session.cursor
            if g.wrong { w.wrong = true }
            if g.state == .bad || w.state == .bad { w.state = .bad }
            else if g.state == .hidden { w.state = .hidden }
            else if g.state == .missed { w.state = .missed }
            j += 1
        }
        let hold = holdSeg == w.seg && !w.prior && !w.revealed
        return WordView(word: w, isCursor: cursor, hint: hint, peek: peek,
                        weak: highlightWeak && weakSet.contains(w.gid), chronic: highlightWeak && chronicSet.contains(w.gid),
                        size: size ?? fontSize, tashkeel: tashkeel, hold: hold, glyph: glyph, glyphFont: glyphFont, quranFont: quranFont, noColor: noColor)
            .equatable()
            .contentShape(Rectangle())
            .contextMenu {
                if Config.on("reports") {
                    Button { reporting = ReportTarget(word: w, text: item.title) } label: {
                        Label("إبلاغ عن الكلمة", systemImage: "exclamationmark.bubble")
                    }
                }
            }
    }

    /// Takes the screen to word `c` wherever it is. The text is laid out a part at a time, and a
    /// word far away has no view yet to scroll to: first to the part that holds it, then to it.
    private func jump(to c: Int, proxy: ScrollViewProxy, anchor: UnitPoint = UnitPoint(x: 0.5, y: 0.25)) {
        let w = onScreen(c)
        let part = partID(w)
        // (The text stays lit while it moves: dimmed and lit again, it was seen to blink.)
        if let part { proxy.scrollTo(part, anchor: anchor) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            proxy.scrollTo(w, anchor: anchor)
            if jumping { withAnimation(.easeIn(duration: 0.2)) { jumping = false } }
        }
    }

    /// Gives the text another shape with no blink: a picture of the old one stays over it until the new one is in its place.
    private func change(_ flip: () -> Void) {
        let tops = tracker.segTops
        let first = tops.filter { $0.value >= -8 }.min { $0.value < $1.value } ?? tops.max { $0.value < $1.value }
        tracker.kept = first?.key ?? onScreen(session.cursor)
        tracker.keptAt = first.map { min(0.8, max(0, $0.value) / max(tracker.viewportHeight, 1)) } ?? 0.25
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        if let window, tracker.frame.width > 0 {
            var r = tracker.frame
            r.size.height = window.bounds.maxY - r.minY   // (the text passes under the bar, to the screen's edge)
            cover = UIGraphicsImageRenderer(bounds: r).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) }
        }
        flip()
        if asPages { wantFonts(near: tracker.kept ?? session.cursor) }
    }

    /// After `change`: the screen is taken to what was being looked at, and the picture let go.
    private func settle(_ proxy: ScrollViewProxy) {
        let shot = cover, w = tracker.kept ?? onScreen(session.cursor), y = tracker.keptAt
        let part = partID(w), name = nameOver(w, at: y)
        let page = asPages ? pageRows.first { $0.ids.contains(w) }?.page : nil
        // The text is laid out a part at a time and its length guessed until then, so one scroll may land far
        // off: again until the word stands still where it was asked to be. (And a page's font on its way
        // from the network is waited for a little.) Neither for ever.
        func step(_ left: Int, at last: CGFloat? = nil, still: Int = 0) {
            guard cover === shot else { return }
            let top = tracker.segTops[w]
            let still = top.map { t in last.map { abs($0 - t) < 1 } ?? false } ?? false ? still + 1 : 0
            let font = page.map { fonts.ready.contains($0) } ?? true
            if left == 0 || still >= 2 && font { withAnimation(.easeInOut(duration: 0.2)) { cover = nil }; return }
            if let name { proxy.scrollTo(name, anchor: .top) }
            else if top != nil { proxy.scrollTo(w, anchor: UnitPoint(x: 0.5, y: y)) }
            else if let part { proxy.scrollTo(part, anchor: .top) }
            DispatchQueue.main.asyncAfter(deadline: .now() + (still >= 2 ? 0.1 : 0.04)) { step(left - 1, at: top, still: still) }
        }
        // (What is known of the words' places is of the old text until the new one is laid out.)
        DispatchQueue.main.async { tracker.segTops = [:]; if let part { proxy.scrollTo(part, anchor: .top) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { step(30) } }
    }

    /// The surah's name when word `w` is the first after it and near the top: the name is shown with it.
    private func nameOver(_ w: Int, at y: CGFloat) -> String? {
        guard item.marks != nil, y * tracker.viewportHeight < 200, var i = segments.firstIndex(where: { $0.1.contains(w) }),
              segments[i].1.first == w else { return nil }
        if i > 0, isBasmala(segments[i - 1].1) { i -= 1 }
        let si = segments[i].1.first.map { session.words[$0].seg } ?? -1
        if asPages { return pageRows.contains { $0.id == "h·" + segments[i].0 } ? "h·" + segments[i].0 : nil }
        guard si == 0 || !(item.heads.flatMap { si >= 0 && si < $0.count ? $0[si] : nil } ?? "").isEmpty else { return nil }
        return partID(segments[i].1.first ?? w)
    }

    /// The part of the laid out text that holds word `w`.
    private func partID(_ w: Int) -> String? {
        // A half has no view until its verse is laid out: the verse is what can be scrolled to.
        if isPoem, let k = segments.firstIndex(where: { $0.1.contains(w) }) { return segments[k - k % 2].0 }
        return asPages
            ? pageRows.first { $0.ids.contains(w) }?.id
            : joined && hadith == nil && item.marks != nil && pageWidth > 36 && !isPoem
            ? mushafLines(pageWidth - 36).first { $0.basmala.contains(w) || $0.lines.contains { $0.contains(w) } }?.id
            : joined && hadith == nil && !isPoem
            ? paragraphs.first { $0.1.contains { $0.contains(w) } }?.0
            : segments.first { $0.1.contains(w) }?.0
    }

    /// The text stays still while the word read is in sight: only the mark moves.
    private func followCursor(_ c: Int, proxy: ScrollViewProxy, again: Bool = false) {
        let h = tracker.viewportHeight
        guard h > 0 else { return }
        // (A frame kept from the word before says nothing of this one.)
        let f = tracker.cursorFrame.flatMap { $0.word == c || $0.word == onScreen(c) ? $0.rect : nil }
        if let f, f.minY >= 0, f.maxY <= h * 0.8 { tracker.followed = c; return }
        // The cursor went far (the recital started over, or the reader began further on) and has
        // no view yet: once more after the layout, then the screen is taken to it.
        if f == nil, abs(c - tracker.followed) > 12 {
            if again { tracker.followed = c; jump(to: c, proxy: proxy) }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { if session.cursor == c { followCursor(c, proxy: proxy, again: true) } } }
            return
        }
        tracker.followed = c
        withAnimation(.easeInOut(duration: 0.35)) {
            proxy.scrollTo(onScreen(c), anchor: UnitPoint(x: 0.5, y: 0.25))
        }
    }

    /// The word drawn on screen for word `c`: a word written together with the one before
    /// it has no view of its own.
    private func onScreen(_ c: Int) -> Int {
        var c = c
        while c > 0, c < session.words.count, session.words[c].glue { c -= 1 }
        return c
    }

    // MARK: bottom

    private var statusLine: String {
        // (While it listens, the call to press the mic has nothing to say.)
        speech.listening ? (session.message == Session.idle ? "أستمع إليك…" : session.message)
            : (speech.status.isEmpty ? session.message : speech.status)
    }

    /// One floating bar, so the text keeps the screen: the mic with what is used most beside it,
    /// and the rest a tap away above it. What is being heard shows only while there is something to say.
    private var bottom: some View {
        // The tour points at what is inside.
        let open = tools || (!toured && hadith == nil)
        let talking = speech.listening || speech.starting || !speech.status.isEmpty || session.message != Session.idle
        return VStack(spacing: 8) {
            if talking {
                VStack(spacing: 2) {
                    // Listening waits for Tilawa: how far its download is, or that it is being set up.
                    if speech.starting, case .loading(let f) = ear.state {
                        Group {
                            if f > 0.01 && f < 0.99 { ProgressView(value: f) } else { ProgressView() }
                        }
                        .tint(Theme.teal)
                        .frame(maxWidth: 220)
                    }
                    // (On a wide screen what was heard takes the place of «أستمع إليك…»: one line, not two.)
                    if !(wide && statusLine == "أستمع إليك…" && !session.heardNow.isEmpty) {
                        Text(statusLine).font(.ui(13)).foregroundColor(Theme.soft).lineLimit(1)
                    }
                    if !session.heardNow.isEmpty {
                        Text("سُمع: " + session.heardNow).font(.ui(12)).foregroundColor(Theme.teal)
                            .lineLimit(1).truncationMode(.head)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, wide ? 4 : 7)
                .glass(Capsule())
                .transition(.opacity)
            }
            // In sight once the mic stops, so it isn't missed in the menu.
            if !wide, reviewable {
                Button { showResult = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checklist").font(.ui(14, weight: .semibold))
                        Text("مراجعة القراءة").font(.ui(14.5, weight: .bold))
                        if session.errs > 0 {
                            Text("أخطاء \(arNum(session.errs))").font(.ui(12.5, weight: .bold)).foregroundColor(Theme.red)
                                .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Theme.redBg))
                        }
                    }
                    .foregroundColor(Theme.teal)
                    .padding(.horizontal, 18).frame(minHeight: 44)
                    .glass(Capsule())
                }
                .transition(.opacity)
            }
            VStack(spacing: 6) {
                if open {
                    ViewThatFits(in: .horizontal) {
                        chips
                        ScrollView(.horizontal, showsIndicators: false) { chips }
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
                HStack(spacing: 0) {
                    barButton("إعادة", icon: "arrow.counterclockwise") {
                        speech.stop()
                        session.restart()
                        if segs == nil, hadith == nil { Progress.clear(item.title) }
                    }
                    .tourTarget("again")
                    barButton(peek ? "إخفاء الكل" : "إظهار الكل", icon: peek ? "eye.slash" : "eye", on: peek) {
                        withAnimation(.easeInOut(duration: 0.2)) { peek.toggle() }
                    }
                    .tourTarget("chip.peek")
                    MicButton(speech: speech, size: wide ? 48 : 64).padding(.horizontal, 6).tourTarget("mic")
                    barButton("اكشف الكلمة", icon: "eye.circle") { session.revealWord() }.tourTarget("reveal")
                    if wide, reviewable {
                        barButton(session.errs > 0 ? "المراجعة (\(arNum(session.errs)))" : "المراجعة", icon: "checklist", on: true) { showResult = true }
                    }
                    barButton("أدوات", icon: open ? "chevron.down" : "ellipsis", on: open) {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { tools.toggle() }
                    }
                    .accessibilityValue(open ? "مفتوحة" : "مغلقة")
                }
            }
            .padding(.horizontal, 6).padding(.vertical, wide ? 3 : 7)
            .glass(RoundedRectangle(cornerRadius: 34, style: .continuous))
            .frame(maxWidth: wide ? 560 : .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .animation(.easeInOut(duration: 0.2), value: talking)
    }

    private var reviewable: Bool { !speech.listening && session.pos > 0 && !session.words.isEmpty }

    private var chips: some View {
        HStack(spacing: 5) {
            chip("تلميح", icon: "lightbulb", on: hint) { hint.toggle() }.tourTarget("chip.hint")
            chip("دقيق", icon: "scope", on: strict) { strict.toggle(); session.strict = strict }
                .accessibilityLabel("التسميع الدقيق")
            chip("اكشف الجملة", icon: "text.append", on: false) { session.revealSentence() }
            if hadith == nil { chip("النطاق", icon: "slider.horizontal.3", on: segs != nil && scopeLabel != "مراجعة الأخطاء") { showRange = true }.tourTarget("chip.range") }
        }
        .padding(.horizontal, 6)
    }

    private func barButton(_ t: String, icon: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.ui(19)).frame(height: 22)
                Text(t).font(.ui(10.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundColor(on ? Theme.teal : Theme.soft)
            .frame(maxWidth: .infinity, minHeight: wide ? 44 : 52)
            .contentShape(Rectangle())
        }
    }

    private func chip(_ t: String, icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.ui(12, weight: .semibold))
                Text(t).font(.ui(13, weight: .semibold))
            }
            .foregroundColor(on ? Theme.teal : Theme.soft)
            .padding(.horizontal, 9)
            .frame(height: 38)
            .background(Capsule().fill(on ? Theme.teal.opacity(0.14) : .clear))
            .contentShape(Capsule())
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Starts and stops listening; pulses while it listens.
struct MicButton: View {
    @ObservedObject var speech: SpeechEngine
    var size: CGFloat = 76
    var body: some View {
        Button { speech.toggle() } label: {
            ZStack {
                if speech.listening { PulseRing() }
                Circle().fill(speech.listening ? Theme.teal : Theme.ink)
                Image(systemName: speech.listening ? "stop.fill" : "mic.fill")
                    .font(.system(size: size * 0.37, weight: .semibold))
                    .foregroundColor(Theme.bg)
            }
            .frame(width: size, height: size)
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

private extension Int {
    /// An id for what is not a word in its place: in the text, an Int id is a word's.
    var probeID: String { "probe\(self)" }
}
