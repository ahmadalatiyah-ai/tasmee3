import Foundation
// swiftc -o /tmp/hafz tools/hafz/main.swift Tasmee3/{Hafz,Session,Arabic}.swift && /tmp/hafz Tasmee3/quran.json
struct File: Decodable { let items: [TextItem] }
let surahs = try! JSONDecoder().decode(File.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))).items
func words(_ t: TextItem) -> [Word] { let s = Session(); s.load(t, quiet: true); return s.words }
var long = 0, all = 0, most = 0, marked = 0
for t in surahs {
    // (Two surahs have no basmala written before them: al-Fatiha, whose first ayah it is, and at-Tawba.)
    let none = t.title == surahs[0].title || t.title.hasSuffix("التوبة"), w = words(t), p = Hafz.parts(w, without: none ? [] : [0])
    precondition(none == (p.all[0].lowerBound == 0), t.title)
    // Every word that is taught is in one piece, in order, all of one ayah; no word is cut from the one it is written with.
    precondition(p.all.flatMap { Array($0) } == w.indices.filter { none || w[$0].seg > 0 }, t.title)
    precondition(p.all.allSatisfy { w[$0.lowerBound].seg == w[$0.upperBound - 1].seg && !w[$0.lowerBound].glue }, t.title)
    all += p.all.count; long += p.all.filter { $0.count > Hafz.most + 3 }.count; most = max(most, p.all.map(\.count).max()!)
    marked += p.all.indices.filter { k in !p.starts.contains(k) && !w[p.all[k].lowerBound - 1].shown.unicodeScalars.contains { "ۖۗۚۘ".unicodeScalars.contains($0) } }.count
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
print("parts", all, "over 15:", long, "longest", most, "cut where no pause is marked:", marked)
let b = words(surahs[1]), pb = Hafz.parts(b)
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
print("ok")
