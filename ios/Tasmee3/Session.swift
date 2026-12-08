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
    }

    func resetProgress() {
        for i in words.indices { words[i].state = .hidden }
        pos = 0; errs = 0; rp = nil; consumed = 0; finished = false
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

    func logEvent(_ s: String) { log.append(s) }

    /// `list` = words returned so far by the current recognition task. `final` = task finished.
    func feed(_ list: [String], final: Bool) {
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

            if !same(heard, pos) {
                // heard word glued from two expected words, or two heard words for one expected word
                let nx = k + 1 < list.count ? AR.norm(list[k + 1]) : ""
                if !nx.isEmpty && AR.same(heard + nx, words[pos].n) {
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
                    words[pos].state = .skipped
                    pos += 1
                    if rs == 1 { consumed = k + 1; k += 1 }
                    continue
                }
            }

            if same(heard, pos) {
                rp = nil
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
                errs += 1
                logEvent("خطأ عند «\(words[pos].txt)» سُمع: \(list[k])")
                words[pos].state = .bad
                consumed = k + 1; k += 1
                message = "غلط، أعد الكلمة أو اضغط اكشف الكلمة"
            }
        }
    }
}
