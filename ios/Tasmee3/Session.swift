import Foundation
import SwiftUI

/// skipped: optional [ ] text the reader left out (grey).
/// missed: a word the app moved past without hearing it right (orange) — the recogniser
/// may have misheard it, or the reader may have said it wrong.
enum WState { case hidden, shown, bad, skipped, missed }

struct Word: Identifiable, Equatable {
    let id: Int
    let seg: Int
    let txt: String
    let n: String
    let opt: Bool
    var state: WState = .hidden
    /// A "[" is shown before this word / a "]" after it (optional text, as on the web version).
    var open = false
    var close = false
    /// Shown by the reveal buttons rather than read, so it doesn't count toward accuracy.
    var revealed = false
    /// Index of this word in the whole text, when only some segments are loaded.
    var gid = 0
    /// Read in an earlier sitting (restored), so it doesn't count in this sitting's numbers.
    var prior = false
    /// How the word is written on screen when that differs from `txt`, which is what is
    /// matched against speech: the Qur'an is shown in the Uthmani script.
    var shown = ""
    /// Written together with the word before it on screen (Uthmani «يَـٰٓأَيُّهَا» for «يَا أَيُّهَا»).
    var glue = false
    /// Passed in red: heard as another word and never read right, the reader having read on (a
    /// du'a, not in strict recitation). Shown, in red; the error it is stays counted.
    var wrong = false
    /// The same in Tanzil's Uthmani text, for Amiri Quran, which doesn't draw every mark of the
    /// Complex's text.
    var shownAlt = ""
    var display: String { shown.isEmpty ? txt : shown }
    func display(amiri: Bool) -> String { amiri && !shownAlt.isEmpty ? shownAlt : display }
}

struct TextItem: Codable, Identifiable {
    let cat: String
    let title: String
    let lines: [String]
    /// The Qur'an only, filled in by Catalog.quran(): the number of the ayah each line is
    /// (0 for a basmala line), shown after it and never read; the name of the surah that
    /// starts at a line, in a juz'; and which juz' this text is.
    var marks: [Int]? = nil
    var heads: [String]? = nil
    var part: Int? = nil
    /// The lines in the Uthmani script, one token for each word of `lines` ("+" for a word
    /// written together with the one before, a no-break space inside a token before a pause mark).
    var shown: [String]? = nil
    var shownAlt: [String]? = nil
    /// Instructions and narrations around a du'a or ziyara (from Haqibat al-Mumin), shown in
    /// small type above the line they go before, and never read: one for each line, "" for none.
    var notes: [String]? = nil
    /// Hashes of earlier lines of a corrected text: a published list still holding one shows these lines.
    var was: [String]? = nil
    /// Under which header the text is listed in a grouped sub-section (sections.json): the
    /// Ma'sum it is of, or the city of the shrine.
    var group: String? = nil
    /// The book a short du'a or a hirz is from, shown under it as a narration's is.
    var src: String? = nil
    var id: String { title }
}

/// Session log kept in the app's Documents folder (Documents/tasmee3-log.txt), so it can be
/// read from a Mac over the cable with `xcrun devicectl device copy from` when a reading
/// gets stuck, without screenshots.
enum LogFile {
    private static let queue = DispatchQueue(label: "tasmee3.log")
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static var url: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("tasmee3-log.txt")
    }

    /// Off in the Mac replay tool (tools/replay), which reports on its own.
    static var enabled = true

    static func write(_ line: String) {
        guard enabled else { return }
        let stamp = formatter.string(from: Date())
        queue.async {
            guard let url = url, let data = "\(stamp) \(line)\n".data(using: .utf8) else { return }
            let fm = FileManager.default
            // Keep it small: start over once it passes 2 MB (the previous one is kept as .old).
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 2_000_000 {
                let old = url.appendingPathExtension("old")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: url, to: old)
            }
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(data); try? h.close()
            } else {
                try? data.write(to: url)
            }
        }
    }
}

/// One memorisation session: hidden words, matching against what the recogniser heard.
final class Session: ObservableObject {
    @Published var words: [Word] = []
    @Published var pos = 0
    @Published var errs = 0
    @Published var rp: Int? = nil          // replay pointer (re-reading earlier words)
    /// What the line under the text says while nothing is being read.
    static let idle = "اضغط الميكروفون وابدأ القراءة"
    @Published var message = Session.idle
    @Published var finished = false
    @Published var heardNow = ""            // raw text the recogniser last returned
    var log: [String] = []
    /// The recital starts over, or another text is loaded.
    var onReset: (() -> Void)?
    var autoSkip = false
    /// Never move past a word that wasn't heard right or revealed (only optional [ ] text).
    var strict = false
    /// The heard words come from a recogniser that doesn't mishear (Tilawa, for the Qur'an):
    /// a word not heard was not read, so none is passed over as a recogniser's slip.
    var exactInput = false
    /// What such a recogniser gives for a word it heard read wrong: a word that is nowhere in any text.
    static let unheard = "ززززز"
    /// Title of the loaded text, so progress is only ever saved under the text it belongs to.
    private(set) var title = ""
    var consumed = 0
    /// Index (in the current recognition task's word list) where the word at `pos` was
    /// marked wrong, and the error count before that, so a later revision can undo it.
    private var badAt: Int? = nil
    private var errsBeforeBad = 0
    /// Words that got an error that wasn't later undone as a recognition slip.
    private(set) var errAt: Set<Int> = []
    private var errPos = -1
    /// Index in the task's word list after the last word that moved `pos`: only words from
    /// here on say where the reader is now. `freshPos` is the `pos` it belongs to.
    /// The text is the Qur'an (see `sim`).
    private(set) var quran = false
    private var fresh = 0
    private var freshPos = 0

    /// A new recognition task starts its word list from zero.
    /// The latest heard list (see `feed`).
    private var lastList: [String] = []

    func taskStarted() {
        lastList = []
        consumed = 0
        badAt = nil; recentAt = -1
        fresh = 0; freshPos = pos
    }

    var cursor: Int {
        // At a red word the mark stays on it: following words read again from before it made
        // the mark jump back and forth while the reader was held there.
        if pos < words.count, words[pos].state == .bad { return pos }
        if let r = rp, r + 1 < pos { return r + 1 }
        return pos
    }

    /// `segs`: load only these segments (lines) of the text, for a range or a review.
    func load(_ item: TextItem, segs: Set<Int>? = nil, quiet: Bool = false) {
        quran = item.shown != nil
        var out: [Word] = []
        var gid = 0
        for (si, line) in item.lines.enumerated() {
            if let segs, !segs.contains(si) {
                gid += AR.wordCount(line, quran: item.shown != nil)
                continue
            }
            // Same as the web version: brackets become their own tokens wherever they are
            // (also "]word" or "word["), and are kept on screen around the optional words.
            var opt = false
            var pendingOpen = false
            let lineStart = out.count
            let spaced = line.replacingOccurrences(of: "[", with: " [ ")
                             .replacingOccurrences(of: "]", with: " ] ")
            // The Uthmani tokens, used only when there is exactly one for each word.
            let words = AR.tokens(spaced).filter({ $0 != "[" && $0 != "]" && !AR.norm($0).isEmpty }).count
            var disp = item.shown.flatMap { si < $0.count ? $0[si].split(separator: " ").map(String.init) : nil } ?? []
            if disp.count != words { disp = [] }
            var alt = item.shownAlt.flatMap { si < $0.count ? $0[si].split(separator: " ").map(String.init) : nil } ?? []
            if disp.isEmpty || alt.count != words { alt = [] }
            var di = 0   // the word of the line, in `disp`/`alt`
            for tok in AR.tokens(spaced) {
                let t = tok
                if t == "[" { opt = true; pendingOpen = true; continue }
                if t == "]" {
                    opt = false
                    if !pendingOpen, out.count > lineStart { out[out.count - 1].close = true }
                    pendingOpen = false
                    continue
                }
                let n = AR.norm(t)
                if n.isEmpty { continue }
                // The letters opening a surah are read letter by letter: one word for each name,
                // drawn together as the one word of the mushaf.
                let names = !disp.isEmpty && out.count == lineStart ? AR.openingLetters(t) : nil
                for (k, txt) in (names ?? [t]).enumerated() {
                    var w = Word(id: out.count, seg: si, txt: txt, n: names == nil ? n : AR.norm(txt), opt: opt)
                    if !disp.isEmpty {
                        let d = disp[di]
                        if d == "+" || k > 0 { w.glue = true } else { w.shown = d }
                        if k == 0, !alt.isEmpty, alt[di] != "+" { w.shownAlt = alt[di] }
                    }
                    w.gid = gid; gid += 1
                    if pendingOpen { w.open = true; pendingOpen = false }
                    out.append(w)
                }
                di += 1
            }
        }
        words = out
        if quiet { return }
        title = item.title
        resetProgress()
        log.removeAll()
        LogFile.write("=== بدء: \(item.title) (\(out.count) كلمة)")
    }

    /// What the recogniser hears for this reader's words: when they listen back and say a red
    /// word was read right, what was heard for it is kept (kept by the app, see TasmeeApp), and
    /// the next time it is heard so for that word it is taken.
    enum HeardMemory {
        static var map: [String: Set<String>] = [:]
        static var changed: (() -> Void)?
        static var count: Int { map.values.reduce(0) { $0 + $1.count } }
        static func knows(_ word: String, _ heard: String) -> Bool { map[word]?.contains(heard) ?? false }
        static func learn(_ word: String, _ heard: String) {
            guard (map[word]?.count ?? 0) < 4, !knows(word, heard), count < 2000 else { return }
            map[word, default: []].insert(heard)
            changed?()
        }
        static func forget() { map = [:]; changed?() }
    }

    /// What was heard where each red word was first marked: learned if the reader says it was right.
    private var heardAtErr: [Int: String] = [:]
    /// Where the reader was when a word heard was taken for one read just before (read again).
    private var recentAt = -1, recentK = -1, recentR = -1

    /// A copy of where the recital got to, to be reviewed after the session goes on to something else.
    func snapshot() -> Session {
        let s = Session()
        s.words = words; s.pos = pos; s.errs = errs; s.finished = finished
        s.title = title; s.errAt = errAt; s.heardAtErr = heardAtErr
        return s
    }

    /// Words this recital has counted as got wrong (`Progress.tally`).
    var counted: [Int: [Int]] = [:]

    /// «إعادة»: back to where the reader began (`begin`); pressed again there, or begun at the top, to the top.
    func restart() {
        let s = pos > began || errs > 0 ? began : 0
        resetProgress()
        if s > 0 { begin(at: s) }
    }

    func resetProgress() {
        counted.removeAll()
        began = 0
        // (On a copy, set once: each change to the published list copies it, seconds for al-Baqara.)
        var w = words
        for i in w.indices { w[i].state = .hidden; w[i].revealed = false; w[i].prior = false; w[i].wrong = false }
        words = w
        errAt.removeAll(); errPos = -1; heardAtErr.removeAll()
        pos = 0; errs = 0; rp = nil; consumed = 0; finished = false; badAt = nil; recentAt = -1
        fresh = 0; freshPos = 0
        message = Session.idle
        heardNow = ""
        onReset?()
    }

    // MARK: buttons

    func revealWord() {
        guard pos < words.count else { return }
        words[pos].state = .shown
        words[pos].revealed = true
        logEvent("كشف يدوي: \(words[pos].txt)")
        pos += 1
        freshPos = pos
        skipTrailingOptional()
        checkFinish()
    }

    func revealSentence() {
        guard pos < words.count else { return }
        let s = words[pos].seg
        while pos < words.count && words[pos].seg == s {
            words[pos].state = .shown
            words[pos].revealed = true
            pos += 1
        }
        freshPos = pos
        skipTrailingOptional()
        checkFinish()
    }

    /// The reader listened and says these words were read right: the recogniser's slip, not theirs.
    func forgive(_ ids: [Int]) {
        for i in ids where i <= pos && i < words.count {
            if errAt.remove(i) != nil {
                errs = max(0, errs - 1)
                errsBeforeBad = max(0, errsBeforeBad - 1)
            }
            words[i].state = .shown
            words[i].revealed = false
            words[i].wrong = false
            if i == pos {   // the word the reading is held up at: go on after it
                pos += 1
                badAt = nil; rp = nil
                message = "أكمل من حيث توقّفت"
            }
        }
        for i in ids where i < words.count {
            guard let h = heardAtErr[i], h.count >= 2, h != words[i].n else { continue }
            // Heard as the word before or after: the order was off, not the word.
            if (i > 0 && words[i - 1].n == h) || (i + 1 < words.count && words[i + 1].n == h) { continue }
            Session.HeardMemory.learn(words[i].n, h)
            logEvent("تعلّم: «\(words[i].txt)» تُسمع \(h)")
        }
        logEvent("قال القارئ إنها صحيحة: \(ids.map { words[$0].txt }.joined(separator: " "))")
        skipTrailingOptional()
        checkFinish()
    }

    // MARK: matching

    /// Two words alike; in the Qur'an also with the recogniser's usual letter mix-ups.
    private func sim(_ a: String, _ b: String) -> Bool { AR.same(a, b) || (quran && AR.sameQuran(a, b)) }

    /// One heard word for two of the text, or two heard for one: all of both, near enough
    /// («تلاها» is not «إذا تلاها»).
    private func glued(_ h: String, _ e: String) -> Bool { h.count >= e.count - 1 && sim(h, e) }

    /// The word at `i` heard with its harakat written out as letters, which Apple does with short
    /// words: «صَلِّ» as «صلي», «كُنِ» as «كوني», «أُمَّ» as «أمه», «رَبِّ» as «ربي». Each added letter
    /// must be the long vowel of the haraka on the letter before it (or «ه» after the last).
    private func vowelWritten(_ heard: String, _ i: Int) -> Bool {
        let e = Array(words[i].n), h = Array(heard)
        guard h.count > e.count, h.count - e.count <= 2, !e.isEmpty else { return false }
        var vowel: [Character?] = []
        for u in words[i].txt.unicodeScalars {
            switch u.value {
            case 0x064E, 0x064B: if !vowel.isEmpty { vowel[vowel.count - 1] = "ا" }
            case 0x064F, 0x064C: if !vowel.isEmpty { vowel[vowel.count - 1] = "و" }
            case 0x0650, 0x064D: if !vowel.isEmpty { vowel[vowel.count - 1] = "ي" }
            default: if !AR.norm(String(u)).isEmpty { vowel.append(nil) }
            }
        }
        guard vowel.count == e.count else { return false }
        func match(_ hi: Int, _ ei: Int) -> Bool {
            if ei == e.count { return hi == h.count }
            guard hi < h.count, h[hi] == e[ei] else { return false }
            if match(hi + 1, ei + 1) { return true }
            guard let v = vowel[ei], hi + 1 < h.count else { return false }
            let x = h[hi + 1], last = hi + 1 == h.count - 1
            // (`norm` writes a last «ي» as «ا».)
            guard x == v || (last && v == "ي" && x == "ا") || (last && ei == e.count - 1 && x == "ه") else { return false }
            return match(hi + 2, ei + 1)
        }
        return match(0, 0)
    }

    private func same(_ heard: String, _ i: Int) -> Bool {
        guard i < words.count else { return false }
        let e = words[i].n
        // Tilawa's words are the text's own, as written: only the word itself is it («وبعزتك» is
        // not «وبعظمتك», though they look alike).
        if exactInput { return heard == e }
        // A letter of a surah's opening letters, by its name: that name and nothing close to it
        // («الم» said as one word isn't «ألف»).
        if AR.isLetterName(words[i].txt) && (words[i].glue || !words[i].shown.isEmpty) {
            // Apple sends «يا» and then revises it to «ياسين»: the two letters read one after
            // the other, written as one word. The earlier letter was already taken.
            let joined = i > 0 && words[i].glue && AR.isLetterName(words[i - 1].txt) && heard == words[i - 1].n + e
            return heard == e || AR.sameLetter(heard, e) || joined
        }
        if sim(heard, e) { return true }
        if !quran && vowelWritten(heard, i) { return true }
        if Session.HeardMemory.knows(e, heard) { return true }
        // Apple often hears «ابن» as «أبناء» ("يا أبناء أمير", "وأبناء آكلة").
        if Session.ibn.contains(dropWaw(e)) && Session.ibnHeard.contains(dropWaw(heard)) { return true }
        // A long word cut short by the recogniser ("بالت" for "بالتمكين").
        if heard.count >= 4 && e.count >= 7 && e.hasPrefix(heard) { return true }
        return false
    }

    private static let farthest = 10
    /// How many words in a row may be passed over as not heard (orange). A du'a or ziyara: a word
    /// or two the recogniser lost; a reader who left out more is held at the first, as asked,
    /// unless «تجاوز الكلمات غير المسموعة» is on. (The Qur'an has its own, stricter, rules.)
    private var reach: Int { autoSkip ? 40 : quran ? Session.farthest : 2 }
    private static let ibn: Set<String> = ["ابن", "بن"]
    private static let ibnHeard: Set<String> = ["ابناء", "ابنا", "ابن", "بن"]
    private func dropWaw(_ w: String) -> String { w.hasPrefix("و") && w.count > 2 ? String(w.dropFirst()) : w }

    private func recent(_ h: String) -> Int? {
        if let r = rp, r + 1 < pos, same(h, r + 1) { return r + 1 }
        var j = 1
        while j <= 15 && pos - j >= 0 {
            if same(h, pos - j) { return pos - j }
            j += 1
        }
        return nil
    }

    /// Moved past without hearing it: orange, unless it was optional [ ] text (grey).
    /// A short word repeated close by ("وإلى رسوله وإلى أمير المؤمنين") is often heard only
    /// once by Apple: if it wasn't marked wrong, count it as read.
    /// In the Qur'an a whole verse (two words or more, not the basmala) left out is the reader's
    /// slip: the reader who read a verse, left out the next two and went on to the fourth is held
    /// at the first word left out, in red, unless following along (the user, 17 Dec 2026). A
    /// verse the recogniser lost is read again, or passed with «قرأتها صحيحة».
    private func skipsWholeVerse(_ missed: [Int]) -> Bool { !leftOutVerses(missed).isEmpty }
    private func leftOutVerses(_ missed: [Int]) -> [ClosedRange<Int>] {
        guard quran && !autoSkip, !missed.isEmpty else { return [] }
        let set = Set(missed)
        var out: [ClosedRange<Int>] = []
        for seg in Set(missed.map { words[$0].seg }) {
            let qs = words.indices.filter { words[$0].seg == seg }
            guard qs.count >= 2, qs.allSatisfy({ set.contains($0) }) else { continue }
            if qs.map({ words[$0].n }).joined(separator: " ") == Session.basmala { continue }
            out.append(qs.first!...qs.last!)
        }
        return out
    }
    private static let basmala = ["بسم", "الله", "الرحمن", "الرحيم"].map { AR.norm($0) }.joined(separator: " ")

    private func markMissed(_ q: Int) {
        if words[q].opt { words[q].state = .skipped; return }
        let n = words[q].n
        let near = max(0, q - 3)..<min(words.count, q + 4)
        if words[q].state != .bad && n.count <= 4 && near.contains(where: { $0 != q && words[$0].n == n }) {
            words[q].state = .shown
            return
        }
        words[q].state = .missed
    }

    /// The word at `pos` is passed over, the reader having read on right. A du'a, not in strict
    /// recitation: a word is red or orange, never both, and counted once (the user, 19 Dec 2026).
    /// Heard as another word, it is the reader's slip: it stays red (shown, `wrong`), one error,
    /// and the reader goes on. Not heard at all (`lost`: what was heard there is the text further
    /// on), or heard nearly as written (the recogniser's way with it), it is orange and no error.
    /// `heard`: what stands in its place now, when that is known.
    private func pass(_ q: Int, heard: String? = nil, lost: Bool) {
        guard !quran, !words[q].opt, q == pos, words[q].state == .bad else { markMissed(q); return }
        // (Strict recitation passes a red word only as the recogniser's way with a tiny one: `tiny`.)
        if strict {
            if errAt.remove(q) != nil { errs = max(0, errs - 1) }
            markMissed(q)
            return
        }
        // A word of the text just before, said in its place («وبقوتك» for «وبجبروتك»): taken as
        // read again when heard, and the word after it found this one missing.
        let earlier = recentAt == q && (badAt ?? -9) - recentK == 1 && recentR != q - 1
        // (What was first heard there was the next word of the text: this one was lost.)
        let next = q + 1 < words.count && heardAtErr[q] == words[q + 1].n
        if earlier || (!lost && !next && !((heard ?? heardAtErr[q]).map { nearlySame($0, q) } ?? true)) {
            words[q].state = .shown
            words[q].wrong = true
            return
        }
        if errAt.remove(q) != nil { errs = max(0, errs - 1) }
        markMissed(q)
    }

    /// `h` may be the recogniser's way with the word at `q`: a short word («في», «من»: it mixes
    /// them all the time), its start («الرز» for «الرزية»), or most of its letters («ترجمت» for
    /// «وألجمت»), letters it takes for one another counting as one.
    private func nearlySame(_ h0: String, _ q: Int) -> Bool {
        if words[q].n.count <= 2 { return true }
        let h = Session.core(h0, sound: true), e = Session.core(words[q].n, sound: true)
        let (s, l) = h.count <= e.count ? (h, e) : (e, h)
        if s.isEmpty || (s.count >= 2 && l.hasPrefix(s)) { return true }
        guard s.count * 2 >= l.count else { return false }
        var pool = Array(l), hit = 0
        for c in s { if let x = pool.firstIndex(of: c) { pool.remove(at: x); hit += 1 } }
        return hit * 10 >= s.count * 6
    }

    /// Strict recitation of a du'a: `h` heard for the word at `pos`, a word of one or two letters
    /// («بِهِ» heard "أبي", «لا» heard "لو"), is the recogniser's way with it, when the two words
    /// after it are heard right: Apple writes these words as it likes, and held the reader at
    /// «بي» for half a minute (19 Dec 2026). A word that shares no letter with it («من» for «في») isn't.
    private func tiny(_ h: String) -> Bool {
        strict && !quran && !words[pos].opt && words[pos].n.count <= 2 && h.count <= 4 && h.contains(where: words[pos].n.contains)
    }

    /// A word without «و» and «ال» before it; `sound`: letters Apple takes for one another as one.
    private static func core(_ w0: String, sound: Bool) -> String {
        var w = Substring(sound ? String(w0.map { soundOf[$0] ?? $0 }) : w0)
        if w.hasPrefix("و") && w.count > 3 { w = w.dropFirst() }
        if w.hasPrefix("ال") && w.count > 3 { w = w.dropFirst(2) }
        return String(w)
    }

    /// Picks up a saved reading: the words before `p` are shown as read.
    func restore(_ p: Int) {
        guard p > 0, p <= words.count else { return }
        var w = words
        for q in 0..<p { w[q].state = w[q].opt ? .skipped : .shown; w[q].prior = true }
        words = w
        pos = p
        message = "أكمل من حيث توقّفت"
        checkFinish()
    }

    /// The word this reading began at, when not the top.
    private var began = 0

    /// The reader began at word `p`, not at the top (a long surah, read from any ayah), with
    /// nothing read yet: the words before it stay hidden and aren't counted.
    func begin(at p: Int) {
        guard p > pos, p < words.count, errs == 0, rp == nil,
              words[..<p].allSatisfy({ $0.state == .hidden || $0.state == .shown && !$0.revealed }) else { return }
        pos = p; began = p; freshPos = p; fresh = 0; consumed = 0
        message = "بدأتَ من هنا"
        logEvent("بدء القراءة من «\(words[p].txt)» (\(p))")
    }

    /// The same, found once words before `p` were already marked: the reader wasn't reading them, so
    /// they are hidden again and none of them counts. (Not after help was asked for.)
    func found(at p: Int) {
        guard p > pos, p < words.count, !finished, words[..<p].allSatisfy({ $0.prior || !$0.revealed }) else { return }
        for q in 0..<p where !words[q].prior && words[q].state != .hidden { words[q].state = .hidden; words[q].wrong = false }
        errs = 0; errAt.removeAll(); errPos = -1; heardAtErr.removeAll()
        rp = nil; badAt = nil; recentAt = -1; lastList = []
        begin(at: p)
    }

    /// Takes back the words from `p` on, passed a moment ago: something was said before word
    /// `p` that isn't in the text (Tilawa tells it only once the reader is past it). The next
    /// word heard wrong then stops the reader at `p`.
    func back(to p: Int) {
        guard p >= 0, p < pos, pos - p <= 12, words[p..<pos].allSatisfy({ ($0.state == .shown || $0.state == .skipped) && !$0.prior }) else { return }
        for q in p..<pos { words[q].state = .hidden; words[q].wrong = false }
        pos = p; rp = nil
        logEvent("رجوع إلى «\(words[p].txt)» (\(p)): قيلت قبلها كلمة ليست في النص")
    }

    /// A du'a heard by Tilawa, not in strict recitation: the reader, held at the red word at
    /// `pos`, has read on right, and is at word `p`. The words gone past that were read (`read`)
    /// are shown; the others, said wrong or left out, stay red, one error each, and the reader
    /// goes on (see `pass`).
    func goOn(to p: Int, read: Set<Int>) {
        guard exactInput, !quran, !strict, p > pos, p <= words.count, words[pos].state == .bad else { return }
        let red = (pos..<p).filter { !words[$0].opt && !read.contains($0) }
        for q in pos..<p {
            if words[q].opt { words[q].state = .skipped; continue }
            words[q].state = .shown
            if !read.contains(q) {
                words[q].wrong = true
                if errAt.insert(q).inserted { errs += 1 }
            }
        }
        logEvent("بقيت حمراء ومضى القارئ: \(red.map { words[$0].txt }.joined(separator: " "))")
        // (What was heard so far is spent: the words heard wrong at the red word aren't for this one.)
        pos = p; freshPos = p; rp = nil; badAt = nil; consumed = lastList.count; fresh = consumed
        message = Session.idle
        skipTrailingOptional(); checkFinish()
    }

    /// The same, for a word passed a moment ago that Tilawa is only now sure was said wrong, or
    /// had a word added before it: red where it is, one error, and the reader isn't taken back.
    func markWrong(_ w: Int) {
        guard exactInput, !quran, !strict, w >= 0, w < pos, !words[w].opt, !words[w].prior, words[w].state == .shown, !words[w].wrong else { return }
        words[w].wrong = true
        if errAt.insert(w).inserted { errs += 1 }
        logEvent("خطأ عُرف بعد المضي: «\(words[w].txt)» (\(w))")
    }

    /// Words read so far that need another look: wrong, unheard or revealed (by `id`).
    var weakIDs: [Int] {
        words.prefix(pos).filter { !$0.opt && (errAt.contains($0.id) || $0.state == .missed || $0.revealed) }.map(\.id)
    }

    /// Segments that hold a word to look at again, in text order.
    var weakSegs: [Int] {
        var out: [Int] = []
        for i in weakIDs where !out.contains(words[i].seg) { out.append(words[i].seg) }
        return out
    }

    /// Share of the words passed so far that were read right (not revealed, missed or wrong).
    /// (Words still hidden behind the place are those before where the reader began: not read, so not counted.)
    var accuracy: Int? {
        var passed = 0, good = 0
        for w in words.prefix(pos) where !w.opt && !w.prior && w.state != .hidden {
            passed += 1
            if w.state == .shown && !w.revealed && !errAt.contains(w.id) { good += 1 }
        }
        guard passed > 0 else { return nil }
        return good * 100 / passed
    }

    /// Words the app moved past without hearing them right, for the count under the text.
    var missedCount: Int { words.reduce(0) { $0 + ($1.state == .missed ? 1 : 0) } }

    private func skipTrailingOptional() {
        if pos < words.count && words[pos...].allSatisfy({ $0.opt }) {
            for q in pos..<words.count { words[q].state = .skipped }
            pos = words.count
        }
    }

    private func checkFinish() {
        if pos >= words.count && !finished && !words.isEmpty {
            finished = true
            let m = missedCount
            message = m == 0 ? "أحسنت، أكملت النص"
                : "أكملت النص — \(m) كلمة لم تُسمع (بالبرتقالي): راجعها"
        }
    }

    func logEvent(_ s: String) {
        log.append(s)
        LogFile.write(s)
    }

    // MARK: optional spans

    private func spanStart(_ i: Int) -> Int {
        var s = i
        while s > 0 && words[s - 1].opt { s -= 1 }
        return s
    }

    /// First non-optional word at or after `i`.
    private func spanEnd(_ i: Int) -> Int {
        var e = i
        while e < words.count && words[e].opt { e += 1 }
        return e
    }

    /// Matches heard words, in order, against the text from `from`. Short words (≤ 2 letters,
    /// like «يا») and optional words may be passed over, at most two in a row, since the
    /// recogniser often drops them. Returns the next text position and the words passed over.
    /// Also accepted: one heard word for two expected ones ("عبدالله"), and one misheard word
    /// in the middle of the run when the heard word after it fits ("يا أبناء أمير" for
    /// "يا بن أمير").
    /// A revision can merge, split or drop earlier heard words ("دفعت كم" → "دفعتكم"), which
    /// shifts the list under `consumed`: the next word to check is no longer at that index.
    /// Find it again from the last two matched words. If the word at `pos` was marked wrong
    /// from a shifted index, and the shift put the right word back in view, take the mark off.
    private func reanchor(_ list: [String]) {
        // Tilawa's words are never revised: nothing to re-anchor.
        guard !exactInput, pos >= 2, pos < words.count,
              words[pos - 1].state == .shown, words[pos - 2].state == .shown else { return }
        let bad = words[pos].state == .bad
        let base = bad ? (badAt ?? consumed) : consumed
        guard base > 0 else { return }
        func fits(_ j: Int) -> Bool {
            // (The first word of the task, alone: a piece heard after it and taken as its tail was
            // then written as the next word, "فشرطوا ت" → "فشرطوا ذلك".)
            if j == 1, !list.isEmpty { return sim(AR.norm(list[0]), words[pos - 1].n) }
            guard j >= 2, j <= list.count else { return false }
            return sim(AR.norm(list[j - 1]), words[pos - 1].n) && sim(AR.norm(list[j - 2]), words[pos - 2].n)
        }
        if base <= list.count && sim(AR.norm(list[base - 1]), words[pos - 1].n) { return }
        for d in [-1, 1, -2, 2, -3, 3, -4, -5, -6, -7, -8] where fits(base + d) {
            if bad {
                // Only when the shift brings the right word itself into view: a shift alone took
                // the red mark off, and the next heard word put it back, over and over (the word
                // blinked red and the reader thought the app had gone back).
                let j = base + d
                guard d < 0, j < list.count, sim(AR.norm(list[j]), words[pos].n) else { return }
                words[pos].state = .hidden
                errs = errsBeforeBad; errAt.remove(errPos)
                badAt = nil; rp = nil
                logEvent("تصحيح: «\(words[pos].txt)» — تغيّر ترتيب ما سُمع")
            }
            consumed = base + d
            fresh = consumed; freshPos = pos
            return
        }
    }

    /// `h` heard for the word at `pos`, then `c1` `c2` for the two after it: `h` was the
    /// recogniser's slip. Careful in strict recitation and in the Qur'an, where a like verse is
    /// near («والنهار إذا جلاها» for «والقمر إذا تلاها»): `h` must look like the word written,
    /// and in the Qur'an one of the two after it be the very word.
    private func confirmsSlip(_ h: String, _ c1: String, _ c2: String, lastCut: Bool) -> Bool {
        guard same(c1, pos + 1), same(c2, pos + 2) || (lastCut && startsWord(c2, pos + 2)) else { return false }
        // (A du'a, not strict: the reader went on, whatever was heard there; see `pass`.)
        if !strict && (autoSkip || !quran) { return true }
        return misheard(h, pos) && (!quran || c1 == words[pos + 1].n || c2 == words[pos + 2].n)
    }

    /// The first heard word not yet matched to the text. The ones before it were read before
    /// `pos`; a like passage further on must not take them again («إذا تلاها» read, then
    /// «والسماء» heard where «والنهار إذا جلاها» was left out, in al-Shams).
    /// Found as the heard word after the latest one that is the word before `pos`.
    private func unmatchedFrom(_ list: [String], _ k: Int) -> Int {
        if pos > 0 {
            for j in stride(from: k, through: max(fresh, k - 14), by: -1) where same(AR.norm(list[j]), pos - 1) { return j + 1 }
        }
        return words[pos].state == .bad ? min(badAt ?? k, k) : max(fresh, k - 11)
    }

    /// A heard word that may be the recogniser's slip for the word at `i`: either is short, or
    /// most letters of the shorter are in the longer, «و» and «ال» set aside («والنهار» isn't
    /// «والقمر»; «لا» may be «إذا»). `sound`: letters Apple takes for one another count as one
    /// («ثنائي» for «فناء»).
    private func misheard(_ h0: String, _ i: Int, sound: Bool = false) -> Bool {
        let h = Session.core(h0, sound: sound), e = Session.core(words[i].n, sound: sound)
        if h.count <= 2 || e.count <= 2 { return true }
        var pool = Array(h.count >= e.count ? h : e)
        var hit = 0
        for c in (h.count >= e.count ? e : h) { if let x = pool.firstIndex(of: c) { pool.remove(at: x); hit += 1 } }
        return hit * 10 >= min(h.count, e.count) * 6
    }

    static let soundOf: [Character: Character] = ["ث": "ف", "ذ": "ز", "ظ": "ز", "ض": "ز", "ص": "س", "ط": "ت", "ء": "ا"]

    /// `a` then `b` are two words in a row of the text after the red word at `pos`.
    private func readsAhead(_ a: String, _ b: String) -> Bool {
        guard !a.isEmpty, !b.isEmpty, max(a.count, b.count) >= 3, pos + 1 < words.count - 1 else { return false }
        for t in (pos + 1)..<min(words.count - 1, pos + 41) where same(a, t) && same(b, t + 1) { return true }
        return false
    }

    /// The last word of a partial result is often cut short ("الوصي" for "الوصيين").
    private func startsWord(_ h: String, _ i: Int) -> Bool {
        guard i < words.count, h.count >= 3 else { return false }
        return words[i].n.hasPrefix(String(h.dropLast()))
    }

    /// A word ending in tanwin fath written by Apple as its start and «أن» ("رد أن" for «رِدْءاً»,
    /// whose hamza it doesn't write at all).
    private func tanweenSplit(_ h: String, _ nx: String) -> Bool {
        guard !quran, nx == "ان", h.count >= 2, pos + 1 < words.count, words[pos + 1].n != "ان",
              words[pos].txt.unicodeScalars.contains(where: { $0.value == 0x064B }) else { return false }
        let e = words[pos].n.filter { $0 != "ء" }
        return e.hasPrefix(h) && e.count - h.count <= 2
    }

    /// A short word read on into a word with «ال», whose «ال» isn't said: "بيسو" for «بيَ السوء».
    private func gluedOverArticle(_ h: String) -> Bool {
        guard !quran, pos + 1 < words.count, words[pos].n.count <= 3, words[pos + 1].n.hasPrefix("ال"), words[pos + 1].n.count > 3 else { return false }
        return glued(h, words[pos].n + words[pos + 1].n.dropFirst(2))
    }

    private func isSplitTail(_ list: [String], _ k: Int) -> Bool {
        guard k > 0, pos > 0, words[pos - 1].state == .shown else { return false }
        let h = AR.norm(list[k]), prev = AR.norm(list[k - 1]), w = words[pos - 1].n
        guard h.count >= 1, h.count <= 3, w.count > h.count + 1, sim(prev, w) else { return false }
        return w.hasSuffix(h) || (h.count >= 2 && w.hasSuffix(String(h.dropFirst())))
            || sim(prev + h, w)
    }

    private func align(_ hs: [String], from: Int) -> (next: Int, passed: [Int])? {
        // In the Qur'an no word may differ: like verses differ in one word («والليل» for «والنهار»).
        var e = from, i = 0, subs = strict || (quran && !autoSkip) ? 0 : 1
        var passed: [Int] = []
        while i < hs.count {
            let h = hs[i]
            guard e < words.count else { return nil }
            if same(h, e) { e += 1; i += 1; continue }
            if e + 1 < words.count && sim(h, words[e].n + words[e + 1].n) { e += 2; i += 1; continue }
            // two heard words for one expected word ("رتب" "كم" for "رتبكم")
            if i + 1 < hs.count && sim(h + hs[i + 1], words[e].n) { e += 1; i += 2; continue }
            if e > from, i > 0, hs[i].count <= 3, words[e - 1].n.count > hs[i].count + 1,
               words[e - 1].n.hasSuffix(hs[i]) || (hs[i].count >= 2 && words[e - 1].n.hasSuffix(String(hs[i].dropFirst()))) {
                i += 1; continue   // split-off tail of the word just matched ("مراتب" "بكم")
            }
            // passed-over short or optional words
            var f = e
            while f < words.count && f - e < 2 && ((words[f].n.count <= 2 && !strict) || words[f].opt) && !same(h, f) { f += 1 }
            if f > e && f < words.count && same(h, f) {
                passed += Array(e..<f); e = f + 1; i += 1; continue
            }
            // one misheard word, not at either end of the run
            if subs > 0 && i > 0 && i + 1 < hs.count && e + 1 < words.count && same(hs[i + 1], e + 1) {
                subs -= 1; e += 1; i += 1; continue
            }
            // or one word Apple dropped inside the run ("تضاد في ولا تنازع" for
            // "تضاد في حكمك ولا تنازع"); it is passed over (orange)
            if subs > 0 && i > 0 && e + 1 < words.count && same(h, e + 1) {
                subs -= 1; passed.append(e); e += 2; i += 1; continue
            }
            return nil
        }
        return (e, passed)
    }

    /// The recogniser often misses a word completely (e.g. «العالمين») while the reader goes
    /// on. If the latest heard words (ending at `k`) fit the text a little after `pos`, the
    /// words in between were not caught: show them in grey and continue from there.
    /// If the word at `pos` had already been marked wrong, that one error stays.
    /// The more words passed over ("من قتالكم برئت" heard as "من قال لكم بارتي"), the more
    /// heard words must fit after them; up to ten words can be passed over (the recogniser
    /// sometimes drops a whole phrase when it restarts after a pause). Words that already
    /// matched before `pos` are not enough (six new ones for a long jump, two for a short):
    /// in «وسعت كل شيء وبسلطانك الذي» the first three were read in their own place, and say nothing about a later «ملأت كل شيء وبسلطانك الذي».
    private func resyncPastMissedWord(_ list: [String], _ k: Int, final: Bool) -> Bool {
        guard k < list.count else { return false }
        // A du'a heard by Tilawa: what it gives is where the reader is, not guesses at words
        // (TilawaFeed already takes a word or two it lost as read). Passing words here on the
        // likeness of common words («التي», «كل شيء» come again and again) took a line the reader
        // left out as read.
        if exactInput && !quran && !autoSkip { return false }
        // One word misheard in its place ("ومن" for "وابن") and the next two heard right
        // ("سيد الوصي…"): move on now. The reader sees the red word and may stop, so waiting
        // for more words would leave both waiting. In strict recitation only a short word, or
        // one heard nearly as written: Apple hears «إذا» as «لا», a reader's other word is wrong.
        // Strict recitation of a du'a passes no red word at all: the reader says it again.
        if words[pos].state == .bad, let b = badAt, b + 2 == k,
           pos + 2 < words.count, !(strict && !quran) || tiny(AR.norm(list[b])),
           confirmsSlip(AR.norm(list[b]), AR.norm(list[b + 1]), AR.norm(list[b + 2]), lastCut: k == list.count - 1 && !final) {
            logEvent("لم يُلتقط: \(words[pos].txt) — سُمع مكانها: \(list[b]) ثم \(list[b + 1]) \(list[b + 2])")
            pass(pos, heard: AR.norm(list[b]), lost: false)
            words[pos + 1].state = .shown
            words[pos + 2].state = .shown
            pos += 3
            return true
        }
        // Strict recitation passes over nothing more: the reader is held at the word.
        if strict { return false }
        // A du'a whose lines begin alike («اللهم اغفر لي الذنوب التي…», five times in Kumayl): the
        // reader went back and is reading on from there, word after word. That is not yet the
        // next line: wait for the word that tells them apart (taken as the next line, a line said
        // twice left the words after it marked as not heard).
        if !quran, k > 0, let r = rp, r + 1 < pos, same(AR.norm(list[k]), r + 1), same(AR.norm(list[k - 1]), r) { return false }
        // Three new heard words that are, word for word, the text one to three words ahead
        // ("قد في الحمل وقد خاب من" for «قد أفلح من زكاها وقد خاب من»): the recogniser lost a
        // word or two and the reader went on. Waiting for five made the reader stop at the red
        // word and nothing moved.
        if words[pos].state == .bad, k - fresh + 1 >= 3, k - 2 >= unmatchedFrom(list, k) {
            let hs = list[(k - 2)...k].map { AR.norm($0) }
            if hs.allSatisfy({ !$0.isEmpty }), hs.filter({ $0.count >= 3 }).count >= 2,
               !(pos >= 2 && (0..<3).allSatisfy({ same(hs[$0], pos - 2 + $0) })) {
                for skip in 1...min(3, reach) where pos + skip + 2 < words.count
                    && (0..<3).allSatisfy({ same(hs[$0], pos + skip + $0) })
                    && !skipsWholeVerse(Array(pos..<(pos + skip))) {
                    let missed = words[pos..<(pos + skip)].map { $0.txt }.joined(separator: " ")
                    logEvent("لم يُلتقط: \(missed) — سُمع بعده: \(list[(k - 2)...k].joined(separator: " "))")
                    for q in (pos + 1)..<(pos + skip) { markMissed(q) }
                    pass(pos, lost: (badAt ?? -1) >= k - 2)
                    for q in (pos + skip)..<(pos + skip + 3) { words[q].state = .shown }
                    pos += skip + 3
                    return true
                }
            }
        }
        // A reader who left out whole lines is held at the first of them; only following along
        // («تجاوز الكلمات غير المسموعة», or the open text) goes further.
        for skip in 1...reach where pos + skip < words.count {
            // One missed word needs two long heard words after it ("اشهم" then
            // "وأتباعهم أولياءهم"); more missed words need more.
            // Past three words the reader (or the recogniser) dropped a whole phrase: six heard
            // words must fit after it before the app jumps there.
            let need = skip <= 3 ? (final ? 1 : 2) + skip : 6
            guard k - fresh + 1 >= (skip <= 3 ? 2 : 6) else { continue }
            for st in stride(from: max(unmatchedFrom(list, k), k - 12), through: k - need + 1, by: 1) {
                let hs = list[st...k].map { AR.norm($0) }.filter { !$0.isEmpty }
                guard hs.count >= need, hs.count >= 3 || (hs.allSatisfy({ $0.count >= 4 }) && (final || k < list.count - 1)),
                      let (next, passed) = align(hs, from: pos + skip),
                      !skipsWholeVerse(Array(pos..<(pos + skip)) + passed.filter { $0 < next }) else { continue }
                let missed = words[pos..<(pos + skip)].map { $0.txt }.joined(separator: " ")
                logEvent("لم يُلتقط: \(missed) — سُمع بعده: \(list[st...k].joined(separator: " "))")
                for q in (pos + 1)..<(pos + skip) { markMissed(q) }
                pass(pos, lost: (badAt ?? -1) >= st)
                for q in (pos + skip)..<next { if passed.contains(q) { markMissed(q) } else { words[q].state = .shown } }
                pos = next
                return true
            }
        }
        return sparseResync(list, k)
    }

    /// The recogniser drops words now and then all through a slow recitation ("تبا له وتب ماك
    /// سيصل ذات امرأة في" for «تبت يدا أبي لهب وتب ما أغنى عنه ماله وما كسب سيصلى نارا ذات
    /// لهب وامرأته…»): no three heard words in a row fit, though the reader goes on right.
    /// Line up the new heard words with the next forty words of the text, in order, as many as
    /// fit. If at least three long ones fit, half of what was heard or more, the latest heard
    /// words among them and the first not far off, go on after the last: what fit shown, what
    /// was not heard in between passed over (orange).
    private func sparseResync(_ list: [String], _ k: Int) -> Bool {
        let lo = max(fresh, k - 11, unmatchedFrom(list, k))
        guard k - lo + 1 >= 4 else { return false }
        let hs = list[lo...k].map { AR.norm($0) }
        let w = min(words.count - pos, 40)
        guard w > 1 else { return false }
        var dp = Array(repeating: Array(repeating: 0, count: w + 1), count: hs.count + 1)
        for i in 1...hs.count {
            for j in 1...w {
                let fit = !hs[i - 1].isEmpty && same(hs[i - 1], pos + j - 1) ? dp[i - 1][j - 1] + 1 : 0
                dp[i][j] = max(dp[i - 1][j], dp[i][j - 1], fit)
            }
        }
        var pairs: [(h: Int, t: Int)] = []
        // End at the nearest text that gives the most matches: when the last heard word could
        // match here or further on («حتى يلقى ربه», later «حتى مضى» in the Shaqshaqiya), the
        // further one would mark every word in between missed.
        var i = hs.count, j = w
        while j > 1 && dp[i][j - 1] == dp[i][w] { j -= 1 }
        while i > 0 && j > 0 {
            if !hs[i - 1].isEmpty && same(hs[i - 1], pos + j - 1) && dp[i][j] == dp[i - 1][j - 1] + 1 {
                pairs.insert((i - 1, j - 1), at: 0); i -= 1; j -= 1
            } else if dp[i - 1][j] >= dp[i][j - 1] { i -= 1 } else { j -= 1 }
        }
        let long = pairs.filter({ hs[$0.h].count >= 3 }).count
        guard long >= 3, pairs.count * 2 >= hs.count,
              let first = pairs.first, let last = pairs.last, last.h >= hs.count - 2 else { return false }
        // Farther than the usual jump only on strong evidence: a whole stretch the recogniser
        // never heard (al-Shams offline, «قد أفلح» to «فكذبوه» lost), then six long words or
        // more in order, three in four of what was heard, and only at the start of what was heard
        // after a break: a reader who forgot a passage and went on without a break is still told.
        if first.t > reach
            && !(long >= 6 && pairs.count * 4 >= hs.count * 3 && lo == 0 && first.h <= 1) { return false }
        let shown = Set(pairs.map { pos + $0.t })
        let end = pos + last.t
        // No more passed over than twice what was heard: a few common words far apart («وعلى»,
        // «اللهم» in زيارة عاشوراء, where the same phrases come again and again) aren't the reader
        // forty words on.
        if end - pos + 1 - shown.count > 2 * hs.count + 4 { return false }
        // Nor, in a du'a, more in a row than `reach`.
        if !quran && !autoSkip {
            var run = 0, longest = 0
            for q in pos...end { if shown.contains(q) || words[q].opt { run = 0 } else { run += 1; longest = max(longest, run) } }
            if longest > reach { return false }
        }
        // A verse left out with nothing heard where it should be was left out by the reader; with
        // something heard there ("ماك" for «ما أغنى عنه ماله وما كسب») the recogniser lost it.
        for v in leftOutVerses((pos...end).filter { !shown.contains($0) }) {
            let before = pairs.last(where: { pos + $0.t < v.lowerBound })?.h ?? -1
            let after = pairs.first(where: { pos + $0.t > v.upperBound })?.h ?? hs.count
            if after - before <= 1 { return false }
        }
        let missed = (pos...end).filter { !shown.contains($0) }.map { words[$0].txt }.joined(separator: " ")
        logEvent("لم يُلتقط: \(missed) — سُمع متفرقًا: \(list[lo...k].joined(separator: " "))")
        for q in pos...end where q != pos || shown.contains(q) { if shown.contains(q) { words[q].state = .shown } else { markMissed(q) } }
        if !shown.contains(pos) { pass(pos, lost: pairs.contains { lo + $0.h == (badAt ?? -1) }) }
        pos = end + 1
        return true
    }

    /// The heard word at `list[k]` doesn't fit at `pos`, which is inside an optional [ ] span
    /// or right after one. Optional text often starts like the text after it (زيارة عاشوراء:
    /// "[ السلام عليك يا خيرة الله … ] السلام عليك يا بن أمير…"), so a reader who skipped it
    /// got matched into it. If the latest heard words (ending at `k`, at least two) fit the
    /// text right after the span, mark the span skipped and continue from there.
    private func realignAfterOptional(_ list: [String], _ k: Int) -> Bool {
        let start: Int, end: Int
        if pos < words.count && words[pos].opt {
            start = spanStart(pos); end = spanEnd(pos)
        } else if pos > 0 && words[pos - 1].opt {
            start = spanStart(pos - 1); end = pos
        } else {
            return false
        }
        guard end < words.count, k < list.count else { return false }
        // Longest window first: the earliest heard word that still lets everything fit.
        for st in max(0, k - 12)..<k {
            let hs = list[st...k].map { AR.norm($0) }.filter { !$0.isEmpty }
            guard hs.count >= 2, let (next, passed) = align(hs, from: end) else { continue }
            for q in start..<end { words[q].state = .skipped }
            for q in end..<next { if passed.contains(q) { markMissed(q) } else { words[q].state = .shown } }
            pos = next
            logEvent("تجاوز ما بين الأقواس عند «\(words[start].txt)» — سُمع: \(list[st...k].joined(separator: " "))")
            return true
        }
        return false
    }

    /// `list` = words returned so far by the current recognition task. `final` = task finished.
    func feed(_ list: [String], final: Bool) {
        // Tilawa follows a du'a without its optional [ ] text (TilawaText) and never gives its
        // words: passed at once, so the same words after it aren't taken for it.
        if exactInput { while pos < words.count && words[pos].opt { words[pos].state = .skipped; pos += 1 } }
        // On the device (no internet) the recogniser starts its list over after every pause
        // ("بسم الله الرحمن الرحيم", then "الكوثر", then "إن"): what it heard before the pause is
        // gone, not revised. Read the new list from its start, as a new task.
        // A list that starts over is one or two words long, and its first word is none of
        // the words heard before (a revision changes a word into a like one).
        if let first = list.first.map({ AR.norm($0) }), list.count <= 2, consumed > 0,
           !lastList.isEmpty, !lastList.contains(where: { sim(first, $0) }),
           !(max(0, pos - consumed - 1)..<pos).contains(where: { same(first, $0) }) {
            taskStarted()
        }
        lastList = list.map { AR.norm($0) }
        // The recogniser revises earlier words of a task as it goes. If the word that was
        // marked wrong now appears correctly among the words heard since, it was a
        // recognition slip, not the reader's: accept it, undo the errors it caused, and
        // carry on from the word after it.
        if pos < words.count, words[pos].state == .bad, let b = badAt, b < list.count,
           b < list.count - 1 || final,
           realignAfterOptional(list, b) {
            // The revised word shows the reader had skipped the [ ] text before it.
            errs = errsBeforeBad; errAt.remove(errPos)
            rp = nil; badAt = nil
            consumed = b + 1
            message = Session.idle
            skipTrailingOptional(); checkFinish()
        } else if pos > 0, pos < words.count, words[pos].state == .bad, let b = badAt,
                  b > 0, b - 1 < list.count, words[pos - 1].state == .shown,
                  glued(AR.norm(list[b - 1]), words[pos - 1].n + words[pos].n) {
            // A revision merged the previous word with this one ("عبد" "الله" → "عبدالله").
            words[pos].state = .shown
            logEvent("تصحيح: «\(words[pos].txt)» كانت ملتصقة بالكلمة قبلها")
            errs = errsBeforeBad; errAt.remove(errPos)
            pos += 1
            rp = nil; badAt = nil
            consumed = b
            message = Session.idle
            skipTrailingOptional(); checkFinish()
        } else if pos < words.count, words[pos].state == .bad, let b = badAt, b <= list.count {
            let stop = final ? list.count : list.count - 1
            var i = b, wentOn = false
            while i < stop {
                // Two heard words in a row that are the text further on: the reader went on
                // past the red word («ورأيت الناس يدخلون في دين الله» after «نصر» in al-Nasr).
                // The same word said later in what they read («الله») isn't the red one read.
                // In a du'a the reader held at the word says it again after having read on, and
                // Apple writes it first in pieces ("ف بشرط" for «فشرطوا»), which were taken as wrong,
                // then whole: the red word followed by the word after it is the red one, read.
                if i > b, readsAhead(AR.norm(list[i - 1]), AR.norm(list[i])) { if quran { break }; wentOn = true }
                if same(AR.norm(list[i]), pos), !wentOn || (i + 1 < list.count && pos + 1 < words.count
                    && (same(AR.norm(list[i + 1]), pos + 1) || (i + 1 == list.count - 1 && !final && startsWord(AR.norm(list[i + 1]), pos + 1)))) {
                    words[pos].state = .shown
                    logEvent("تصحيح: «\(words[pos].txt)» سُمعت صحيحة بعد المراجعة")
                    errs = errsBeforeBad; errAt.remove(errPos)
                    pos += 1
                    rp = nil; badAt = nil
                    consumed = i + 1
                    message = Session.idle
                    skipTrailingOptional(); checkFinish()
                    break
                }
                i += 1
            }
        }

        reanchor(list)
        var k = consumed
        while k < list.count {
            if pos >= words.count { return }
            if pos != freshPos { fresh = k; freshPos = pos }
            let heard = AR.norm(list[k])
            if heard.isEmpty { consumed = k + 1; k += 1; continue }
            let isLast = (k == list.count - 1) && !final

            // optional words: jump over them if the heard word matches a later word
            if words[pos].opt && !same(heard, pos) {
                var j = pos + 1
                var f = -1
                while j < words.count {
                    if same(heard, j) { f = j; break }
                    if !words[j].opt { break }
                    j += 1
                }
                if f >= 0 {
                    for q in pos..<f { words[q].state = .skipped }
                    pos = f
                }
            }

            // The recogniser merged two words in a revision ("عبد" "الله" → "عبدالله"), which
            // shifts the list: the word at `pos` was already said, inside the previous heard word.
            if !same(heard, pos), k > 0, pos > 0, words[pos - 1].state == .shown,
               glued(AR.norm(list[k - 1]), words[pos - 1].n + words[pos].n) {
                badAt = nil; rp = nil
                words[pos].state = .shown
                pos += 1
                skipTrailingOptional(); checkFinish()
                if pos >= words.count { return }
                continue   // re-check the same heard word against the next expected word
            }

            // The recogniser split a pronoun ending off the previous word ("دفعت" "كم" for
            // "دفعتكم"); the previous word already matched, so this piece is just its tail.
            if !same(heard, pos), isSplitTail(list, k) {
                consumed = k + 1; k += 1
                continue
            }

            if !same(heard, pos) && realignAfterOptional(list, k) {
                rp = nil; badAt = nil
                consumed = k + 1; k += 1
                skipTrailingOptional(); checkFinish()
                if pos >= words.count { return }
                continue
            }

            if !same(heard, pos) {
                // heard word glued from two expected words, or two heard words for one expected word
                let nx = k + 1 < list.count ? AR.norm(list[k + 1]) : ""
                if !nx.isEmpty && (glued(heard + nx, words[pos].n) || tanweenSplit(heard, nx)) {
                    badAt = nil
                    words[pos].state = .shown
                    pos += 1
                    consumed = k + 2; k += 2
                    skipTrailingOptional(); checkFinish()
                    if pos >= words.count { return }
                    continue
                }
                var m = -1
                if pos + 1 < words.count && (glued(heard, words[pos].n + words[pos + 1].n) || gluedOverArticle(heard)) {
                    m = pos + 1
                } else if pos + 2 < words.count && words[pos + 1].opt
                            && glued(heard, words[pos].n + words[pos + 2].n) {
                    m = pos + 2
                }
                if m >= 0 {
                    badAt = nil
                    for q in pos...m {
                        if words[q].opt && q < m { words[q].state = .skipped } else { words[q].state = .shown }
                    }
                    pos = m + 1
                    consumed = k + 1; k += 1
                    skipTrailingOptional(); checkFinish()
                    if pos >= words.count { return }
                    continue
                }
            }

            if !exactInput, !same(heard, pos) && resyncPastMissedWord(list, k, final: final) {
                rp = nil; badAt = nil
                consumed = k + 1; k += 1
                skipTrailingOptional(); checkFinish()
                if pos >= words.count { return }
                continue
            }

            // recogniser missed one word but heard the next two correctly
            if !exactInput, !same(heard, pos) && pos + 2 < words.count {
                let h1 = k + 1 < list.count ? AR.norm(list[k + 1]) : ""
                let h2 = k + 2 < list.count ? AR.norm(list[k + 2]) : ""
                var rs = 0
                if !h1.isEmpty && !h2.isEmpty && same(h1, pos + 1) && same(h2, pos + 2) {
                    rs = 1
                } else if same(heard, pos + 1) && !h1.isEmpty && same(h1, pos + 2) {
                    rs = 2
                }
                // A short word the recogniser may have dropped or written its own way, and the two
                // words after it not both heard yet: wait for them. Taken up at once, the heard word
                // was an error at the short word, or a word read before, and the reader was held
                // («لك» in «فشرطوا لك ذلك», heard "فشرطوا ذلك").
                // (A red word, in strict recitation: only read again from the word before it, and
                // dropped again: «فشرطوا ذلك» heard a second time for «فشرطوا لك ذلك».)
                let red = words[pos].state == .bad
                let again = strict && !quran && k > 0 && pos > 0 && same(AR.norm(list[k - 1]), pos - 1)
                let short = !words[pos].opt && (!red || again) && (strict ? words[pos].n.count <= 3 : autoSkip || words[pos].n.count <= 2)
                if rs == 0, !final, !quran, short, k + 2 >= list.count, same(heard, pos + 1) || (!red && tiny(heard)) { break }
                // (Strict recitation of a du'a: a tiny word in the recogniser's own way.)
                if rs == 1, tiny(heard), words[pos].state != .bad {
                    logEvent("لم يُلتقط: \(words[pos].txt) — سُمع مكانها: \(list[k])")
                    markMissed(pos)
                    pos += 1
                    consumed = k + 1; k += 1
                    continue
                }
                // Only the start of the word came through ("يخ" for «يخفى», "صد" for «صدور»), and the
                // next two are right: it was read.
                if rs == 1 && heard.count >= 2 && words[pos].n.count >= 4
                    && words[pos].n.hasPrefix(heard) && !words[pos].opt {
                    logEvent("قُبلت «\(words[pos].txt)» من أولها: \(list[k])")
                    badAt = nil
                    words[pos].state = .shown
                    pos += 1
                    consumed = k + 1; k += 1
                    continue
                }
                // In the Qur'an the recogniser drops words of any length («إنا أعطيناك الكوثر» heard
                // "إنا الكوثر"); elsewhere only short ones are taken as dropped.
                // In the Qur'an the two after it must be the very words, not a like verse
                // («والنهار إذا جلاها» isn't «والقمر إذا تلاها» without «والقمر»).
                let exact = rs == 1 ? h1 == words[pos + 1].n && h2 == words[pos + 2].n
                    : rs == 2 && heard == words[pos + 1].n && h1 == words[pos + 2].n
                // Strict recitation: only a short word («من», «إذا», «وما»), which Apple drops all the time.
                // (In a du'a, not when another word was heard in its place, or the word is red: «آخر» for «أول».)
                if !(strict && !quran && (rs == 1 || (red && !again))), (strict ? words[pos].n.count <= 3 : autoSkip || words[pos].n.count <= 2 || (quran && exact)) && rs != 0 && !words[pos].opt {
                    logEvent("لم يُلتقط: \(words[pos].txt)")
                    pass(pos, lost: false)
                    badAt = nil
                    pos += 1
                    if rs == 1 { consumed = k + 1; k += 1 }
                    continue
                }
            }

            // The red word heard again while the reader reads on past it («تلاها والنهار إذا»
            // with «إذا» red after «والقمر»): the same word further on, not the red one read.
            let ahead = words[pos].state == .bad && k > 0 && readsAhead(AR.norm(list[k - 1]), heard)
            if same(heard, pos) && !ahead {
                rp = nil; badAt = nil
                words[pos].state = .shown
                pos += 1
                consumed = k + 1; k += 1
                skipTrailingOptional(); checkFinish()
                if pos >= words.count { return }
            } else if isLast {
                break
            } else if let r = recent(heard) {
                rp = r
                if heard.count >= 4 && !sim(heard, words[pos].n), dropWaw(heard) == dropWaw(words[r].n) { recentAt = pos; recentK = k; recentR = r }
                consumed = k + 1; k += 1
                message = "أنتظر الكلمة المطلوبة…"
            } else {
                // One error per stuck word, not one for every word read after it.
                if words[pos].state != .bad {
                    errsBeforeBad = errs
                    errs += 1
                    badAt = k
                    errPos = pos
                    errAt.insert(pos)
                    heardAtErr[pos] = AR.norm(list[k])
                }
                logEvent("خطأ عند «\(words[pos].txt)» (\(pos)) سُمع: \(list[k]) — آخر ما سُمع: \(list.suffix(8).joined(separator: " "))")
                words[pos].state = .bad
                consumed = k + 1; k += 1
                message = "خطأ، أعد الكلمة أو اضغط «اكشف الكلمة»"
            }
        }
    }
}
