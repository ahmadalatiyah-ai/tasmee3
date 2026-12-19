import Foundation

/// On trial: a second opinion on the Qur'an while Tilawa follows the reader, from the Arabic
/// phoneme model in place of Apple's recogniser (`SecondEar`). The model's letters are laid against
/// the text by a `PhonemeFeed` that keeps its own place beside the reader's; a word it heard as
/// another word, once the reader is past it, takes them back to it. It never moves the reader on.
final class PhonemeSecond {
    private let feed: PhonemeFeed
    /// Where the feed is, in the text.
    private(set) var at = 0
    private var lastPos = -1
    /// Words heard wrong that the reader (as Tilawa has them) is not yet past.
    private var waiting: [Int: Date] = [:]
    private var times: [Int: Int] = [:]
    /// The first words after the feed is put at the reader's place are heard from their middle.
    private var sureFrom = 0
    private var clock = Date()
    /// Where `Session` is, and whether it is stopped at a word.
    var pos: (() -> Int)?
    var held: (() -> Bool)?
    /// Word `i` was read as another word; returns whether the reader was taken back to it.
    var onWrong: ((Int) -> Bool)?
    var log: [String] { feed.log }

    /// As `SecondEar`: a word is taken back at most so often, and only if passed a moment ago.
    static let tries = 2, back = 12
    /// The feed is put at the reader's place again when it is this far behind or ahead of it, or
    /// when the reader's place moves by more than `jump` words at once (they began elsewhere).
    static let ahead = 8, jump = 4
    static let grace = 2, keep = 6.0

    init(words: [Word]) {
        feed = PhonemeFeed(words: words, quran: true)
        feed.expected = { [unowned self] in self.at }
        feed.held = { false }
        feed.onWords = { [unowned self] w, _ in
            if w.last == PhonemeFeed.wrong, self.at >= self.sureFrom { self.waiting[self.at] = self.clock }
            self.at += 1
        }
    }

    func hear(_ s: String, now: Date = Date()) { sync(now); feed.hear(s, now: now); fire(now) }
    func tick(now: Date = Date()) { sync(now); feed.tick(now: now); fire(now) }

    private func sync(_ now: Date) {
        clock = now
        let p = pos?() ?? 0
        if lastPos < 0 || held?() == true || p < lastPos || p - lastPos > Self.jump || at < p - Self.back || at > p + Self.ahead {
            feed.reset(); at = p; sureFrom = p + Self.grace; waiting = [:]
        }
        lastPos = p
    }

    private func fire(_ now: Date) {
        let p = pos?() ?? 0
        for (i, since) in waiting.sorted(by: { $0.key < $1.key }) {
            if now.timeIntervalSince(since) > Self.keep || p - i > Self.back { waiting[i] = nil; continue }
            guard i < p else { continue }
            waiting[i] = nil
            guard times[i, default: 0] < Self.tries else { continue }
            times[i, default: 0] += 1
            if onWrong?(i) == true { lastPos = -1; return }
        }
    }
}
