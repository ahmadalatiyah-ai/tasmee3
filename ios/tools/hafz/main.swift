import Foundation
// swiftc -o /tmp/hafz tools/hafz/main.swift Tasmee3/{Hafz,Session,Arabic}.swift && /tmp/hafz Tasmee3/quran.json Tasmee3/haqiba.json
struct File: Decodable { let items: [TextItem] }
let surahs = try! JSONDecoder().decode(File.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))).items
func words(_ t: TextItem) -> [Word] { let s = Session(); s.load(t, quiet: true); return s.words }
func pieces(_ i: Int, _ w: [Word]) -> Hafz.Parts {
    let none = i == 0 || i == 8
    return Hafz.parts(w, without: none ? [] : [0]) { (i + 1, none ? $0 + 1 : $0) }
}
var long = 0, all = 0, most = 0, listed = 0
for (i, t) in surahs.enumerated() {
    // (Two surahs have no basmala written before them: al-Fatiha, whose first ayah it is, and at-Tawba.)
    let none = t.title == surahs[0].title || t.title.hasSuffix("التوبة"), w = words(t), p = pieces(i, w)
    precondition(none == (p.all[0].lowerBound == 0), t.title)
    // Every word that is taught is in one piece, in order, all of one ayah; no word is cut from the one it is written with.
    precondition(p.all.flatMap { Array($0) } == w.indices.filter { none || w[$0].seg > 0 }, t.title)
    precondition(p.all.allSatisfy { w[$0.lowerBound].seg == w[$0.upperBound - 1].seg && !w[$0.lowerBound].glue }, t.title)
    all += p.all.count; long += p.all.filter { $0.count > Hafz.most + 3 }.count; most = max(most, p.all.map(\.count).max()!)
    // An ayah is cut only at a stop the mushaf marks or at a listed place, and never where it says not to stop.
    for k in p.all.indices where !p.starts.contains(k) {
        let r = p.all[k], line = w.firstIndex { $0.seg == w[r.lowerBound].seg }!, before = w[r.lowerBound - 1].shown.unicodeScalars
        if before.contains(where: { "ۖۗۚۘ".unicodeScalars.contains($0) }) { continue }
        listed += 1
        precondition(!before.contains("ۙ") && Hafz.cuts["\(i + 1):\(w[line].seg + (none ? 1 : 0))"]!.contains(w[line..<r.lowerBound].filter { !$0.glue }.count), t.title)
        precondition(r.count >= Hafz.least && p.all[k - 1].count >= Hafz.least, t.title)
    }
    // A place kept from the way ayat were cut before stays in the same ayah, and never goes past what was learnt.
    let old = Hafz.parts(w, without: none ? [] : [0])
    for k in old.all.indices { let m = Hafz.moved(k, from: old, to: p); precondition(p.all[m].contains(old.all[k].lowerBound), t.title) }
    precondition(Hafz.moved(old.all.count, from: old, to: p) == p.all.count)
    // The days follow one another to the end.
    var at = 0, n = 0
    while at < p.all.count { let d = Hafz.day(p, from: at, lines: 5); precondition(d.lowerBound == at && !d.isEmpty); at = d.upperBound; n += 1 }
    precondition(n == Hafz.days(p, from: 0) { Hafz.day(p, from: $0, lines: 5) })
    // So many ayat a day, whatever their length, from any of them.
    for from in p.starts.sorted().prefix(40) { for a in [1, 3] {
        let d = Hafz.day(p, from: from, ayat: a), last = w[p.all[d.upperBound - 1].lowerBound].seg
        precondition(last == min(w[p.all[from].lowerBound].seg + a - 1, w.last!.seg), t.title)
        let g = Hafz.grouped(p, d)
        precondition(g.all.flatMap { Array($0) } == p.all[d].flatMap { Array($0) } && g.starts.contains(0), t.title)
    } }
}
print("parts", all, "over 15:", long, "longest", most, "cut at a listed place:", listed)
precondition(Hafz.cuts.allSatisfy { !$0.value.isEmpty })
for (i, ayah, want) in [(8, 1, [5, 9]), (5, 1, [9, 5])] { let w = words(surahs[i]), p = pieces(i, w); precondition(p.all.filter { w[$0.lowerBound].seg == ayah }.map(\.count) == want) }
// Letters written as one word are heard, then said from memory: there is nothing to cover half of.
for i in [1, 6, 18, 35, 39] { let w = words(surahs[i]), p = pieces(i, w); precondition(Hafz.steps(p, 0..<1, before: nil).map(\.kind) == [.listen, .whole], surahs[i].title) }
let b = words(surahs[1]), pb = pieces(1, b)
func show(_ ayah: Int) { for r in pb.all where b[r.lowerBound].seg == ayah { print("  ", r.count, b[r].map(\.txt).joined(separator: " ")) } }
show(255); show(282)
let f = words(surahs[88]), pf = Hafz.parts(f, without: [0]), d = Hafz.day(pf, from: 0, ayat: 5), st = Hafz.steps(pf, d, before: nil)
let g = Hafz.grouped(pf, d)
for r in g.all { print("  ", f[r].map(\.txt).joined(separator: " ")) }
precondition(g.all.map { f[$0.lowerBound].seg } == [1, 5])
precondition(st.first?.kind == .listen && st.last?.kind == .whole && st.last?.words == pf.all[0].lowerBound..<pf.all[d.upperBound - 1].upperBound)
precondition(Hafz.steps(pf, d, before: 0..<2).first?.kind == .whole)
precondition(Hafz.next(st, 2, right: true, tries: 0) == 3 && Hafz.next(st, 2, right: false, tries: 1) == 2 && Hafz.next(st, 2, right: false, tries: 2) == 1)
// The day ended early: only what was said from memory counts.
let rec = st.firstIndex { $0.kind == .recall }!
precondition(Hafz.learnt(pf, d, st, before: rec) == 0 && pf.all[Hafz.learnt(pf, d, st, before: rec + 1)].lowerBound == g.all[0].upperBound && Hafz.learnt(pf, d, st, before: st.count) == d.upperBound)
// A basmala between two surahs is stepped over: nothing is joined or said across it.
precondition(Hafz.runs(Hafz.Parts(all: [0..<3, 3..<5, 9..<12], starts: [0, 1, 2]), 0..<3) == [0..<5, 9..<12])
print("ayat al-kursi steps", Hafz.steps(pb, Hafz.day(pb, from: pb.all.firstIndex { b[$0.lowerBound].seg == 255 }!, ayat: 1), before: nil).count)
let one = Hafz.covered(HafzStep(kind: .fade(1), words: 5..<14)), two = Hafz.covered(HafzStep(kind: .fade(2), words: 5..<14))
precondition(one.count == 3 && two.count == 6 && one.isSubset(of: two))
// A word joined to another is covered with it.
precondition(Hafz.covered(HafzStep(kind: .fade(2), words: 0..<5), joined: [1, 3]) == [2, 3, 4])
// A poem goes by the verse, its two halves together, or one after the other when it is long; no two verses are ever mixed.
let poems = try! JSONDecoder().decode(File.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))).items.filter(\.isPoem)
var verses = 0, halved = 0
for t in poems {
    let w = words(t), p = Hafz.parts(w, verses: true)
    func verse(_ i: Int) -> Int { w[i].seg / 2 }
    precondition(p.all.flatMap { Array($0) } == Array(w.indices), t.title)
    precondition(p.starts.count == Set(w.map { $0.seg / 2 }).count, t.title)
    precondition(p.all.allSatisfy { verse($0.lowerBound) == verse($0.upperBound - 1) && ($0.lowerBound == 0 || w[$0.lowerBound - 1].seg != w[$0.lowerBound].seg) }, t.title)
    for k in p.starts { let d = Hafz.day(p, from: k, ayat: 1); precondition(Set(p.all[d].flatMap { $0.map(verse) }).count == 1, t.title) }
    precondition(Hafz.grouped(p, p.all.indices).all == p.all, t.title)
    // A place kept from when they went by the half stays in its verse.
    let old = Hafz.parts(w)
    for k in old.all.indices { precondition(verse(p.all[Hafz.moved(k, from: old, to: p)].lowerBound) == verse(old.all[k].lowerBound), t.title) }
    verses += p.starts.count; halved += p.all.count - p.starts.count
}
print("poems", poems.count, "verses", verses, "learnt by halves", halved)
print("ok")
