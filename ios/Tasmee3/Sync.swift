import Foundation

// What an account keeps: how far the reader got in each text, and the texts they added.
// Each entry carries the time it last changed and the newer one wins. The same as
// android/…/Sync.kt; both apps read and write these two documents.

/// One of the account's documents, `users/{uid}/data/{name}`, held there as JSON text.
protocol SyncDoc: Codable, Equatable {
    static var name: String { get }
    init()
    /// What this phone holds now. Entries that differ from `known` (what was last agreed with
    /// the account) are dated `now`; with no `known` they are dated 0, "never shared".
    static func local(known: Self?, now: Int) -> Self
    /// `self` is this phone's.
    func merged(with account: Self, now: Int) -> Self
    func save()
}

struct ProgressDoc: SyncDoc {
    struct Mark: Codable, Equatable {
        var t: Int, pos: Int, done: Bool, weak: [Int]
        /// `Progress.hard`. Nil in what an app from before it wrote: this phone's is then left alone.
        var hard: [String: [Int]]? = nil
        func same(_ o: Mark) -> Bool { pos == o.pos && done == o.done && weak == o.weak && (hard ?? [:]) == (o.hard ?? [:]) }
    }
    struct Last: Codable, Equatable { var t: Int, title: String }
    static let name = "progress"
    var p: [String: Mark] = [:]
    var last: Last?
    /// Favourites; `on` false: taken off the list. Nil in what an app from before them wrote.
    struct Fav: Codable, Equatable { var t: Int, on: Bool }
    var fav: [String: Fav]?
    /// When known narrations come back, and the ones being learnt: each dated when it changed.
    var recall: [String: Recall]?
    var plan: HadithPlan?

    static func local(known: Self?, now: Int) -> Self {
        let d = UserDefaults.standard
        var titles = Set(known.map { Array($0.p.keys) } ?? [])
        for k in d.dictionaryRepresentation().keys {
            for pre in ["pos.", "done.", "weak.", "hard."] where k.hasPrefix(pre) { titles.insert(String(k.dropFirst(pre.count))) }
        }
        var out = Self()
        for title in titles {
            let m = Mark(t: 0, pos: Progress.pos(title), done: Progress.done(title), weak: Progress.weak(title).sorted(), hard: Progress.hard(title))
            out.p[title] = dated(m, known?.p[title], linked: known != nil, now)
        }
        if let l = Progress.last { out.last = known?.last?.title == l ? known?.last : Last(t: known == nil ? 0 : now, title: l) }
        var favs = known?.fav ?? [:]
        let here = Favourites.all
        for title in here where favs[title]?.on != true { favs[title] = Fav(t: known == nil ? 0 : now, on: true) }
        for (title, f) in favs where f.on && !here.contains(title) { favs[title] = Fav(t: now, on: false) }
        out.fav = favs.isEmpty ? nil : favs
        let recall = HadithStore.recall
        out.recall = recall.isEmpty ? nil : recall
        out.plan = HadithStore.plan
        return out
    }

    private static func dated(_ m: Mark, _ k: Mark?, linked: Bool, _ now: Int) -> Mark? {
        if let k, k.same(m) { return k }
        if k == nil, m.same(Mark(t: 0, pos: 0, done: false, weak: [])) { return nil }
        var m = m
        m.t = linked ? now : 0
        return m
    }

    func merged(with a: Self, now: Int) -> Self {
        var out = a
        for (title, m) in p {
            guard let o = a.p[title] else { out.p[title] = m.t == 0 ? Mark(t: now, pos: m.pos, done: m.done, weak: m.weak, hard: m.hard) : m; continue }
            if m.t == 0 {
                // Read here before signing in: keep the furthest of the two.
                let both = Mark(t: now, pos: max(m.pos, o.pos), done: m.done || o.done, weak: Set(m.weak + o.weak).sorted(),
                                hard: (o.hard ?? [:]).merging(m.hard ?? [:]) { ($0.first ?? 0) >= ($1.first ?? 0) ? $0 : $1 })
                out.p[title] = both.same(o) ? o : both
            } else if m.t > o.t { out.p[title] = m }
        }
        if let l = last, l.t > (a.last?.t ?? -1) { out.last = l.t == 0 ? Last(t: now, title: l.title) : l }
        var favs = a.fav ?? [:]
        for (title, f) in fav ?? [:] {
            let o = favs[title]
            if f.t == 0 { if o?.on != true { favs[title] = Fav(t: now, on: true) } } else if f.t > (o?.t ?? -1) { favs[title] = f }
        }
        out.fav = favs.isEmpty ? nil : favs
        let both = (a.recall ?? [:]).merging(recall ?? [:]) { there, here in here.t > there.t ? here : there }
        out.recall = both.isEmpty ? nil : both
        if let here = plan, here.t > (a.plan?.t ?? -1) { out.plan = here }
        return out
    }

    func save() {
        let d = UserDefaults.standard
        for (title, m) in p {
            if Progress.pos(title) != m.pos { d.set(m.pos, forKey: "pos." + title) }
            if Progress.done(title) != m.done { d.set(m.done, forKey: "done." + title) }
            if Progress.weak(title).sorted() != m.weak { d.set(m.weak, forKey: "weak." + title) }
            if let h = m.hard, h != Progress.hard(title) { d.set(h, forKey: "hard." + title) }
        }
        if let l = last, l.title != Progress.last { d.set(l.title, forKey: "lastTitle") }
        let on = (fav ?? [:]).filter { $0.value.on }, had = Favourites.all
        let new = on.filter { !had.contains($0.key) }.sorted { ($0.value.t, $0.key) < ($1.value.t, $1.key) }.map(\.key)
        Favourites.all = had.filter { on[$0] != nil } + new
        HadithStore.recall = recall ?? [:]
        HadithStore.plan = plan
    }
}

struct TextsDoc: SyncDoc {
    /// No lines: the reader deleted it.
    struct Own: Codable, Equatable { var t: Int, cat: String?, lines: [String]? }
    static let name = "texts"
    var x: [String: Own] = [:]

    static func local(known: Self?, now: Int) -> Self {
        var out = Self()
        for i in UserTexts.load() {
            let k = known?.x[i.title]
            out.x[i.title] = k?.cat == i.cat && k?.lines == i.lines ? k : Own(t: known == nil ? 0 : now, cat: i.cat, lines: i.lines)
        }
        for (title, k) in known?.x ?? [:] where out.x[title] == nil { out.x[title] = k.lines == nil ? k : Own(t: now, cat: nil, lines: nil) }
        return out
    }

    func merged(with a: Self, now: Int) -> Self {
        var out = a
        for (title, m) in x {
            let o = a.x[title]
            guard m.t == 0 else { if m.t > (o?.t ?? -1) { out.x[title] = m }; continue }
            // Added here before signing in. A different text of the same name is kept beside it.
            var name = title, n = 2
            while let there = out.x[name], let lines = there.lines, lines != m.lines { name = "\(title) (\(arNum(n)))"; n += 1 }
            if out.x[name]?.lines == nil { out.x[name] = Own(t: now, cat: m.cat, lines: m.lines) }
        }
        return out
    }

    func save() {
        let had = UserTexts.load()
        var items = had.compactMap { i in x[i.title].flatMap { o in o.lines.map { TextItem(cat: o.cat ?? i.cat, title: i.title, lines: $0) } } }
        let here = Set(had.map(\.title))
        // Deleted on another phone: kept in this one's bin too.
        let went = had.filter { x[$0.title]?.lines == nil }
        if !went.isEmpty { UserTexts.setBin(went.map { UserTexts.Gone(at: Date(), item: $0) } + UserTexts.bin()) }
        for (title, o) in x.sorted(by: { ($0.value.t, $0.key) < ($1.value.t, $1.key) }) where !here.contains(title) {
            if let lines = o.lines { items.append(TextItem(cat: o.cat ?? "نصوصي", title: title, lines: lines)) }
        }
        UserTexts.save(items)
    }
}

/// What was last agreed with the account, kept on the phone.
struct SyncState: Codable {
    var uid: String
    var progress: ProgressDoc?
    var texts: TextsDoc?

    private static var file: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("sync.json")
    }
    static func load() -> SyncState? { file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(SyncState.self, from: $0) } }
    func save() {
        guard let f = Self.file, let d = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: f, options: .atomic)
    }
    static func forget() { if let f = file { try? FileManager.default.removeItem(at: f) } }
    /// Only the texts: the account's id and the progress agreed with it stay.
    static func forgetTexts() {
        if var s = load() { s.texts = nil; s.save() }
    }

    /// The phone was another account's: what that account holds leaves the phone, and only
    /// what was never shared with it stays.
    func removeFromPhone() {
        let d = UserDefaults.standard
        if let progress {
            let now = ProgressDoc.local(known: progress, now: .max)
            for (title, m) in now.p where m.t != .max { for k in ["pos.", "done.", "weak.", "hard.", "hafz2."] { d.removeObject(forKey: k + title) } }
            if now.last?.t != .max { d.removeObject(forKey: "lastTitle") }
            Favourites.all = Favourites.all.filter { now.fav?[$0]?.t == .max }
            HadithStore.recall = HadithStore.recall.filter { progress.recall?[$0.key] == nil }
            if progress.plan != nil { HadithStore.plan = nil }
        }
        if let texts {
            let now = TextsDoc.local(known: texts, now: .max)
            UserTexts.save(UserTexts.load().filter { now.x[$0.title]?.t == .max })
            UserTexts.setBin([])
        }
    }
}
