// A word heard as another that stands close by in the text is red; one misheard as no word of the text is not.
// swiftc -o /tmp/nearby tools/nearby-word/main.swift Tasmee3/{PhonemeFeed,Session,Arabic}.swift && /tmp/nearby   (from ios/)
import Foundation
LogFile.enabled = false
let item = TextItem(cat: "", title: "", lines: ["اللّهُمَّ اغْفِرْ لِيَ الذُّنُوبَ الَّتِي تَهْتِكُ العِصَمَ", "اللّهُمَّ اغْفِرْ لِيَ الذُّنُوبَ الَّتِي تُنْزِلُ النِّقَمَ", "اللّهُمَّ اغْفِرْ لِيَ الذُّنُوبَ الَّتِي تُغَيِّرُ النِّعَمَ", "اللّهُمَّ اغْفِرْ لِيَ الذُّنُوبَ الَّتِي تَحْبِسُ الدُّعاءَ"])
func red(_ heard: [String], _ item: TextItem = item) -> [String] {
    let s = Session(); s.exactInput = true; s.load(item); s.taskStarted()
    let f = PhonemeFeed(words: s.words)
    f.expected = { s.pos }; f.onTaskStart = { s.taskStarted() }; f.onWords = { s.feed($0, final: $1) }
    f.held = { s.pos < s.words.count && s.words[s.pos].state == .bad }
    f.lenient = true; f.onGoOn = { s.goOn(to: $0, read: $1) }; f.onBegin = { s.begin(at: $0) }
    for h in heard { f.hear(h) }
    f.finish()
    return s.words.filter { $0.wrong || $0.state == .bad }.map(\.txt)
}
let ask = "لاهممغفرليذنۥبلتۦ"
func recital(_ a: String, _ b: String, _ c: String) -> [String] { [ask, "تهتك", a, ask, "تنزل", b, ask, "تغير", c, ask, "تحبس", "دعاء"] }
precondition(red(recital("لعصم", "لنقم", "لنعم")) == [])
precondition(red(recital("لعصب", "لنقم", "لنعم")) == [], "a slip of the engine's")
precondition(red(recital("لعصم", "لنعم", "لنقم")) == ["النِّقَمَ", "النِّعَمَ"])
// «يا» leaves a stray sound before a short word, itself half misheard: not a word said wrong.
let light = TextItem(cat: "", title: "", lines: ["أَضاءَ لَهُ كُلُّ شَيْءٍ يا نوُرُ يا قُدُّوسُ يا أَوَّلَ الأَوَّلِينَ وَيا آخِرَ الآخرينَ"])
precondition(red(["ءضاءلهكلشيء", "عۥلر", "ياقدس", "ياوللولين", "وياءاخرلءاخرين"], light) == [])
print("ok")
