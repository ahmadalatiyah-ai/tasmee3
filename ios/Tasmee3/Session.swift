import Foundation
import SwiftUI

enum WState { case hidden, shown, bad, skipped }

struct Word: Identifiable {
    let id: Int
    let seg: Int
    let txt: String
    let n: String
    let opt: Bool
    var state: WState = .hidden
    /// A "[" is shown before this word / a "]" after it (optional text, as on the web version).
    var open = false
    var close = false
}

struct TextItem: Codable, Identifiable {
    let cat: String
    let title: String
    let lines: [String]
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

    static func write(_ line: String) {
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
    @Published var message = "اضغط الميكروفون وابدأ القراءة"
    @Published var finished = false
    @Published var heardNow = ""            // raw text the recogniser last returned
    var log: [String] = []
    var autoSkip = false
    var consumed = 0
    /// Index (in the current recognition task's word list) where the word at `pos` was
    /// marked wrong, and the error count before that, so a later revision can undo it.
    private var badAt: Int? = nil
    private var errsBeforeBad = 0

    /// A new recognition task starts its word list from zero.
    func taskStarted() {
        consumed = 0
        badAt = nil
    }

    var cursor: Int {
        if let r = rp, r + 1 < pos { return r + 1 }
        return pos
    }

    func load(_ item: TextItem) {
        var out: [Word] = []
        for (si, line) in item.lines.enumerated() {
            // Same as the web version: brackets become their own tokens wherever they are
            // (also "]word" or "word["), and are kept on screen around the optional words.
            var opt = false
            var pendingOpen = false
            let lineStart = out.count
            let spaced = line.replacingOccurrences(of: "[", with: " [ ")
                             .replacingOccurrences(of: "]", with: " ] ")
            for tok in spaced.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }) {
                let t = String(tok)
                if t == "[" { opt = true; pendingOpen = true; continue }
                if t == "]" {
                    opt = false
                    if !pendingOpen, out.count > lineStart { out[out.count - 1].close = true }
                    pendingOpen = false
                    continue
                }
                let n = AR.norm(t)
                if n.isEmpty { continue }
                var w = Word(id: out.count, seg: si, txt: t, n: n, opt: opt)
                if pendingOpen { w.open = true; pendingOpen = false }
                out.append(w)
            }
        }
        words = out
        resetProgress()
        log.removeAll()
        LogFile.write("=== بدء: \(item.title) (\(out.count) كلمة)")
    }

    func resetProgress() {
        for i in words.indices { words[i].state = .hidden }
        pos = 0; errs = 0; rp = nil; consumed = 0; finished = false; badAt = nil
        message = "اضغط الميكروفون وابدأ القراءة"
        heardNow = ""
    }

    // MARK: buttons

    func revealWord() {
        guard pos < words.count else { return }
        words[pos].state = .shown
        logEvent("كشف يدوي: \(words[pos].txt)")
        pos += 1
        skipTrailingOptional()
        checkFinish()
    }

    func revealSentence() {
        guard pos < words.count else { return }
        let s = words[pos].seg
        while pos < words.count && words[pos].seg == s {
            words[pos].state = .shown
            pos += 1
        }
        skipTrailingOptional()
        checkFinish()
    }

    // MARK: matching

    private func same(_ heard: String, _ i: Int) -> Bool {
        return i < words.count && AR.same(heard, words[i].n)
    }

    private func recent(_ h: String) -> Int? {
        if let r = rp, r + 1 < pos, same(h, r + 1) { return r + 1 }
        var j = 1
        while j <= 15 && pos - j >= 0 {
            if same(h, pos - j) { return pos - j }
            j += 1
        }
        return nil
    }

    private func skipTrailingOptional() {
        if pos < words.count && words[pos...].allSatisfy({ $0.opt }) {
            for q in pos..<words.count { words[q].state = .skipped }
            pos = words.count
        }
    }

    private func checkFinish() {
        if pos >= words.count && !finished && !words.isEmpty {
            finished = true
            message = "أحسنت، أكملت النص"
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
    private func align(_ hs: [String], from: Int) -> (next: Int, passed: [Int])? {
        var e = from
        var passed: [Int] = []
        for h in hs {
            var gap = 0
            while e < words.count && !same(h, e) {
                guard gap < 2, words[e].n.count <= 2 || words[e].opt else { return nil }
                passed.append(e); e += 1; gap += 1
            }
            if e >= words.count { return nil }
            e += 1
        }
        return (e, passed)
    }

    /// The recogniser often misses a word completely (e.g. «العالمين») while the reader goes
    /// on. If the latest heard words (ending at `k`, at least three) fit the text right after
    /// `pos`, the word at `pos` was not caught: show it in grey and continue from there.
    /// If it had already been marked wrong, that one error stays.
    private func resyncPastMissedWord(_ list: [String], _ k: Int) -> Bool {
        guard pos + 1 < words.count, k < list.count else { return false }
        for st in max(0, k - 12)...max(0, k - 2) where k - st >= 2 {
            let hs = list[st...k].map { AR.norm($0) }.filter { !$0.isEmpty }
            guard hs.count >= 3, let (next, passed) = align(hs, from: pos + 1) else { continue }
            logEvent("لم يُلتقط: \(words[pos].txt) — سُمع بعده: \(list[st...k].joined(separator: " "))")
            words[pos].state = .skipped
            for q in (pos + 1)..<next { words[q].state = passed.contains(q) ? .skipped : .shown }
            pos = next
            return true
        }
        return false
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
            for q in end..<next { words[q].state = passed.contains(q) ? .skipped : .shown }
            pos = next
            logEvent("تجاوز ما بين الأقواس عند «\(words[start].txt)» — سُمع: \(list[st...k].joined(separator: " "))")
            return true
        }
        return false
    }

    /// `list` = words returned so far by the current recognition task. `final` = task finished.
    func feed(_ list: [String], final: Bool) {
        // The recogniser revises earlier words of a task as it goes. If the word that was
        // marked wrong now appears correctly among the words heard since, it was a
        // recognition slip, not the reader's: accept it, undo the errors it caused, and
        // carry on from the word after it.
        if pos < words.count, words[pos].state == .bad, let b = badAt, b < list.count,
           b < list.count - 1 || final,
           realignAfterOptional(list, b) {
            // The revised word shows the reader had skipped the [ ] text before it.
            errs = errsBeforeBad
            rp = nil; badAt = nil
            consumed = b + 1
            message = "اضغط الميكروفون وابدأ القراءة"
            skipTrailingOptional(); checkFinish()
        } else if pos > 0, pos < words.count, words[pos].state == .bad, let b = badAt,
                  b > 0, b - 1 < list.count, words[pos - 1].state == .shown,
                  AR.same(AR.norm(list[b - 1]), words[pos - 1].n + words[pos].n) {
            // A revision merged the previous word with this one ("عبد" "الله" → "عبدالله").
            words[pos].state = .shown
            logEvent("تصحيح: «\(words[pos].txt)» كانت ملتصقة بالكلمة قبلها")
            errs = errsBeforeBad
            pos += 1
            rp = nil; badAt = nil
            consumed = b
            message = "اضغط الميكروفون وابدأ القراءة"
            skipTrailingOptional(); checkFinish()
        } else if pos < words.count, words[pos].state == .bad, let b = badAt, b <= list.count {
            let stop = final ? list.count : list.count - 1
            var i = b
            while i < stop {
                if same(AR.norm(list[i]), pos) {
                    words[pos].state = .shown
                    logEvent("تصحيح: «\(words[pos].txt)» سُمعت صحيحة بعد المراجعة")
                    errs = errsBeforeBad
                    pos += 1
                    rp = nil; badAt = nil
                    consumed = i + 1
                    message = "اضغط الميكروفون وابدأ القراءة"
                    skipTrailingOptional(); checkFinish()
                    break
                }
                i += 1
            }
        }

        var k = consumed
        while k < list.count {
            if pos >= words.count { return }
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
               AR.same(AR.norm(list[k - 1]), words[pos - 1].n + words[pos].n) {
                badAt = nil; rp = nil
                words[pos].state = .shown
                pos += 1
                skipTrailingOptional(); checkFinish()
                if pos >= words.count { return }
                continue   // re-check the same heard word against the next expected word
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
                if !nx.isEmpty && AR.same(heard + nx, words[pos].n) {
                    badAt = nil
                    words[pos].state = .shown
                    pos += 1
                    consumed = k + 2; k += 2
                    skipTrailingOptional(); checkFinish()
                    if pos >= words.count { return }
                    continue
                }
                var m = -1
                if pos + 1 < words.count && AR.same(heard, words[pos].n + words[pos + 1].n) {
                    m = pos + 1
                } else if pos + 2 < words.count && words[pos + 1].opt
                            && AR.same(heard, words[pos].n + words[pos + 2].n) {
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

            if !same(heard, pos) && resyncPastMissedWord(list, k) {
                rp = nil; badAt = nil
                consumed = k + 1; k += 1
                skipTrailingOptional(); checkFinish()
                if pos >= words.count { return }
                continue
            }

            // recogniser missed one word but heard the next two correctly
            if !same(heard, pos) && pos + 2 < words.count {
                let h1 = k + 1 < list.count ? AR.norm(list[k + 1]) : ""
                let h2 = k + 2 < list.count ? AR.norm(list[k + 2]) : ""
                var rs = 0
                if !h1.isEmpty && !h2.isEmpty && same(h1, pos + 1) && same(h2, pos + 2) {
                    rs = 1
                } else if same(heard, pos + 1) && !h1.isEmpty && same(h1, pos + 2) {
                    rs = 2
                }
                if (autoSkip || words[pos].n.count <= 2) && rs != 0 && !words[pos].opt {
                    logEvent("لم يُلتقط: \(words[pos].txt)")
                    badAt = nil
                    words[pos].state = .skipped
                    pos += 1
                    if rs == 1 { consumed = k + 1; k += 1 }
                    continue
                }
            }

            if same(heard, pos) {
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
                consumed = k + 1; k += 1
                message = "أنتظر الكلمة المطلوبة…"
            } else {
                // One error per stuck word, not one for every word read after it.
                if words[pos].state != .bad {
                    errsBeforeBad = errs
                    errs += 1
                    badAt = k
                }
                logEvent("خطأ عند «\(words[pos].txt)» (\(pos)) سُمع: \(list[k]) — آخر ما سُمع: \(list.suffix(8).joined(separator: " "))")
                words[pos].state = .bad
                consumed = k + 1; k += 1
                message = "غلط، أعد الكلمة أو اضغط اكشف الكلمة"
            }
        }
    }
}
