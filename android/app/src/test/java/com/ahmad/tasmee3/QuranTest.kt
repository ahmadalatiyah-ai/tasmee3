package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.Session
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class QuranTest {
    private val file = JSONObject(File("../../ios/Tasmee3/quran.json").readText())
    private val all = Texts.parse(file.getJSONArray("items").toString())

    /** The whole Qur'an, with Tanzil's notice kept, as its terms ask. Every surah but the first and
     *  ninth has the basmala as a line of its own. */
    @Test fun wholeWithItsNotice() {
        assertEquals(114, all.size)
        assertEquals(6236 + 112, all.sumOf { it.lines.size })
        assertTrue(file.getJSONArray("notice").toString().contains("Tanzil Project"))
    }

    /** Progress is kept by title, so a surah may not share one with another text. */
    @Test fun titlesAreTheirOwn() {
        val others = Texts.parse(File("../../ios/Tasmee3/texts.json").readText()).map { it.title } +
            Hadiths.parse(File("../../ios/Tasmee3/hadith.json").readText()).all.map { it.title }
        assertEquals(all.size, all.map { it.title }.toSet().size)
        assertTrue(all.none { it.title in others })
    }

    private val built = Texts.quranFrom(File("../../ios/Tasmee3/quran.json").readText())
    private val parts = built.filter { it.part > 0 }

    /** Every ayah has its number, counting from 1 in each surah; a basmala line has none. */
    @Test fun ayahNumbers() {
        val surahs = built.filter { it.part == 0 }
        assertEquals(114, surahs.size)
        surahs.forEachIndexed { k, s ->
            val m = s.marks!!
            val first = if (k == 0 || k == 8) 1 else 0
            assertEquals(s.title, (first until first + m.size).toList(), m)
        }
        assertEquals(6236, surahs.sumOf { s -> s.marks!!.count { it > 0 } })
    }

    /** The thirty ajza' hold the whole Qur'an once, in order, each starting where it should. */
    @Test fun thirtyAjzaa() {
        assertEquals(30, parts.size)
        assertEquals((1..30).toList(), parts.map { it.part })
        assertEquals(all.flatMap { it.lines }, parts.flatMap { it.lines })
        assertEquals("الجزء الثلاثون", parts.last().title)
        assertEquals(listOf("سورة الفاتحة", "سورة البقرة"), parts[0].heads!!.filter { it.isNotEmpty() })
        assertEquals("سورة البقرة" to 142, parts[1].heads!![0] to parts[1].marks!![0])
        assertEquals("سورة النبأ" to 0, parts[29].heads!![0] to parts[29].marks!![0])
        assertEquals(37, parts[29].heads!!.count { it.isNotEmpty() })
        val others = all.map { it.title } + Texts.parse(File("../../ios/Tasmee3/texts.json").readText()).map { it.title }
        assertTrue(parts.none { it.title in others })
        for (t in parts) {
            val s = Session().apply { load(t, null); taskStarted() }
            val said = s.words.map { AR.stripDiacritics(it.txt) }
            for (n in 1..said.size) s.feed(said.take(n), n == said.size)
            assertTrue(t.title, s.finished && s.errs == 0 && s.missedCount == 0)
        }
    }

    /** Every word has its Uthmani form on screen, or is written together with the word before
     *  it («يَـٰٓأَيُّهَا»); none falls back to the plain script. */
    @Test fun uthmaniForEveryWord() {
        var glued = 0
        for (t in built) {
            val words = Session.wordsOf(t)
            assertTrue(t.title, words.all { it.shown.isNotEmpty() || it.glue })
            assertTrue(t.title, words.all { it.glue || it.shownAlt.isNotEmpty() })
            assertTrue(t.title, words.firstOrNull()?.glue != true)
            glued += words.count { it.glue }
        }
        // each glued word once in its surah and once in its juz': 368 in the text, and 48
        // letter names drawn with the first letter of the opening letters («ألف» «لام» «ميم»)
        assertEquals(2 * (368 + 48), glued)
        // On screen, the Complex's text with its own sukun (ۡ); for Amiri, Tanzil's.
        val fatiha = Session.wordsOf(built.first { it.title == "سورة الفاتحة" })
        assertEquals("بِسۡمِ", fatiha[0].shown)
        assertEquals("بِسْمِ", fatiha[0].shownAlt)
        assertTrue(file.getString("notice_uthmani").contains("Tanzil Quran Text (Uthmani"))
    }

    /** Read right, each surah is finished with every word heard, in the strict way too. */
    @Test fun readRightEachIsFinished() {
        for (strict in listOf(false, true)) for (t in all) {
            val s = Session().apply { this.strict = strict; load(t, null); taskStarted() }
            val said = s.words.map { AR.stripDiacritics(it.txt) }
            for (n in 1..said.size) s.feed(said.take(n), n == said.size)
            assertTrue("${t.title} $strict ${s.pos}/${s.words.size}", s.finished)
            assertTrue(t.title, s.errs == 0 && s.missedCount == 0)
        }
    }

    /** The letters opening 29 surahs (30 places, with «عسق») are read by their names, one
     *  word each; said as one word («الم») they are a mistake. */
    @Test fun openingLetters() {
        val surahs = all
        var places = 0
        for (t in surahs) {
            val ws = Session.wordsOf(t)
            for (si in t.lines.indices) {
                val line = ws.filter { it.seg == si }
                val first = t.lines[si].split(' ').first()
                val names = AR.openingLetters(first) ?: continue
                places++
                assertEquals(t.title, names, line.take(names.size).map { it.txt })
                assertTrue(t.title, line[0].shown.isNotEmpty() && line.drop(1).take(names.size - 1).all { it.glue })
            }
        }
        assertEquals(30, places)
        fun read(title: String, said: List<String>): Session {
            val s = Session().apply { load(surahs.first { it.title == title }, setOf(0, 1)); taskStarted() }
            for (n in 1..said.size) s.feed(said.take(n), n == said.size)
            return s
        }
        val basmala = listOf("بسم", "الله", "الرحمن", "الرحيم")
        assertEquals(0, read("سورة البقرة", basmala + listOf("ألف", "لام", "ميم")).errs)
        // «يس» read by its letters and written «ياسين» (the log of 16 Dec 2026).
        Session().apply { load(surahs.first { it.title == "سورة يس" }, setOf(0, 1)); taskStarted() }.let { s ->
            for (n in 1..4) s.feed(basmala.take(n), false)
            s.feed(basmala + listOf("ياسين"), false)
            s.feed(basmala + listOf("ياسين", "وال"), false)
            s.feed(basmala + "ياسين والقرآن الحكيم".split(" "), true)
            assertEquals(s.log.toString(), 0, s.errs) }
        // Apple writes «ألف» as the number.
        assertEquals(0, read("سورة البقرة", basmala + listOf("1000", "لام", "ميم")).errs)
        assertEquals(0, read("سورة يونس", basmala + "ألف لام راء تلك آيات الكتاب الحكيم".split(" ")).errs)
        assertEquals(0, read("سورة مريم", basmala + "كاف ها يا عين صاد".split(" ")).errs)
        // Said as one word and read on: a mistake on the letters.
        for ((title, said) in listOf("سورة البقرة" to "الم ذلك الكتاب لا ريب فيه", "سورة مريم" to "كهيعص ذكر رحمة ربك عبده",
                "سورة يس" to "يس والقرآن الحكيم", "سورة الرعد" to "المر تلك آيات الكتاب"))
            read(title, basmala + said.split(" ")).let { assertTrue("$title ${it.pos} ${it.log}", it.errs > 0) }
    }

    /** «قد أفلح من زكاها» heard as "قد في الحمل", and the reader goes on: three words heard
     *  word for word just after are enough to follow them there (the log of 16 Dec 2026). */
    @Test fun goesOnAfterAMisheardPhrase() {
        val t = all.first { it.title == "سورة الشمس" }
        val s = Session().apply { load(t, null); taskStarted() }
        val words = Session.wordsOf(t)
        val before = words.takeWhile { AR.norm(it.txt) != "افلح" }.map { AR.stripDiacritics(it.txt) }
        val said = before + "في الحمل وقد خاب من".split(" ")
        for (n in 1..said.size) s.feed(said.take(n), false)
        assertEquals(s.log.toString(), words.indexOfFirst { AR.norm(it.txt) == "دساها" }, s.pos)
    }

    /** The recogniser's usual mix-ups in recitation (the log of 16 Dec 2026) pass in the
     *  Qur'an; another word is still a mistake. */
    @Test fun quranMishearings() {
        fun read(title: String, said: String, from: Int = 0): Session {
            val t = all.first { it.title == title }
            val s = Session().apply { load(t, null); taskStarted() }
            val ws = Session.wordsOf(t).map { AR.stripDiacritics(it.txt) }
            val all = ws.take(from) + said.split(" ")
            for (n in 1..all.size) s.feed(all.take(n), n == all.size)
            return s
        }
        fun at(title: String, word: String) = Session.wordsOf(all.first { it.title == title }).indexOfFirst { AR.norm(it.txt) == AR.norm(word) }
        val yasin = at("سورة يس", "لتنذر")
        assertEquals(0, read("سورة يس", "لتنزيل قوما ما أنذر آباؤهم فهم غافلون", yasin).errs)
        assertEquals(0, read("سورة يس", "أم لم تنظر لهم لا يؤمنون", at("سورة يس", "تنذرهم") - 2).errs)
        assertEquals(0, read("سورة الشمس", "والنهار إذا جاءها والليل إذا يغشاها", at("سورة الشمس", "جلاها") - 2).errs)
        assertEquals(0, read("سورة الشمس", "إذ انبعث عشقها فقال لهم", at("سورة الشمس", "انبعث") - 1).errs)
        // A different word, not a mix-up of letters.
        assertTrue(read("سورة البقرة", "ذلك الكتاب لا شك فيه هدى للمتقين", at("سورة البقرة", "ذلك")).errs > 0)
    }

    /** Offline the recogniser starts its list over after each pause (al-Kawthar read by
     *  al-Husary, on an iPhone with no internet): the app follows each new list. */
    @Test fun followsAListThatStartsOver() {
        val s = Session().apply { load(all.first { it.title == "سورة الكوثر" }, null); taskStarted() }
        val heard = listOf("بسم", "بسم الله", "بسم الله الرحمن", "بسم الله الرحمن الرحيم", "إنا", "إنا أعطيناك",
            "إنا أعطيناك الكوثر", "فصل", "فصل لربك", "فصل لربك وانحر", "إن", "إن شانئك", "إن شانئك هو", "إن شانئك هو الأبتر")
        for ((n, h) in heard.withIndex()) s.feed(h.split(" "), n == heard.size - 1)
        assertEquals(s.log.toString(), s.words.size, s.pos)
        assertEquals(0, s.errs)
    }

    /** al-Masad by al-Husary as Apple's server heard it: words dropped all through. The app
     *  goes on with the reciter, the words it didn't hear passed over (the benchmark, 16 Dec 2026). */
    @Test fun followsSparseHearing() {
        val s = Session().apply { load(all.first { it.title == "سورة المسد" }, null); taskStarted() }
        val heard = "بسم الله الرحمن الرحيم تبا له وتب ماك سيصل ذات امرأة في".split(" ")
        for (n in 1..heard.size) s.feed(heard.take(n), n == heard.size)
        assertTrue(s.log.toString(), s.pos >= Session.wordsOf(all.first { it.title == "سورة المسد" }).indexOfFirst { AR.norm(it.txt) == "ذات" } + 1)
    }

    private fun shams() = Session().apply { load(all.first { it.title == "سورة الشمس" }, null); taskStarted() }

    /** al-Shams offline in the user's voice: the recogniser lost «قد أفلح» … «فكذبوه» and began a new
     *  list after the break. Whole verses are gone, which a reader who left them out can't be told
     *  from, so the app holds at «قد» (the user, 17 Dec 2026: a left-out verse stops the reading). */
    @Test fun holdsAfterAStretchLostInABreak() {
        val s = shams()
        val a = "بسم الله الرحمن الرحيم والشمس وضحاها والقمر إذا تلاها والنهار إذا جلاها والليل إذا يغشاها والسماء وما بناها والأرض وما طحاها ونفس وما سواها فألهمها فجورها وتقواها".split(" ")
        for (n in 1..a.size) s.feed(a.take(n), n == a.size)
        s.taskStarted()
        val b = "فكذب عليهم ربهم بذنبهم فسواها ولا يخاف عقباها".split(" ")
        for (n in 1..b.size) s.feed(b.take(n), n == b.size)
        assertTrue(s.log.toString(), !s.finished && s.words[s.pos].txt.contains("قَدْ"))
    }

    /** The Shaqshaqiya on the phone (16 Dec 2026): the recogniser lost «جذاء … الصغير», then heard
     *  «ويكدح فيها مؤمن حتى». The app took the later «حتى مضى» and marked «حتى يلقى ربه … نهبا» missed. */
    @Test fun aSparseJumpGoesToTheNearestMatch() {
        val texts = Texts.parse(File("../../ios/Tasmee3/texts.json").readText())
        val s = Session().apply { load(texts.first { it.title.startsWith("الخطبة الشقشقية") }, null); taskStarted() }
        val a = "اه و الله لقد تقص فلان وإنه ليعلم أن محلي منها محل القطب من الرحى ينحدر عني السيل ولا يرقى إلي الطير فسدلت دونها ثوبا وطويت عنها كشحا وطفقت أرتئي بين أن أصول بيدي ويكدح فيها مؤمن حتى يلقى ربه فرأيت أن الصبر على هاتا أحجى".split(" ")
        for (n in 1..a.size) s.feed(a.take(n), false)
        val log = s.log.toString()
        assertTrue(log, !log.lines().any { it.contains("لم يُلتقط") && it.contains("يَلْقَى") })
    }

    private fun surah(name: String) = Session().apply { load(all.first { it.title == name }, null); taskStarted() }

    /** A verse read, the next left out, on to the one after: held at the first word left out, in
     *  red, with a break before it and without. */
    @Test fun leftOutVersesAreAnError() {
        for (gap in listOf(false, true)) {
            val s = surah("سورة الشمس")
            val a = "بسم الله الرحمن الرحيم والشمس وضحاها".split(" ")
            for (n in 1..a.size) s.feed(a.take(n), gap && n == a.size)
            if (gap) s.taskStarted()
            val b = "والنهار إذا جلاها والليل إذا يغشاها والسماء وما بناها".split(" ")
            for (n in 1..b.size) s.feed(b.take(n), n == b.size)
            assertTrue(s.log.toString(), s.errs > 0 && s.words[s.pos].txt.contains("وَالْقَمَرِ") && s.words[s.pos].state == com.ahmad.tasmee3.core.WState.BAD)
        }
    }

    /** al-Shams on the iPad: «والنهار إذا جلاها والليل إذا يغشاها» left out. «إذا تلاها», already
     *  read, was taken again for «إذا جلاها», and the app went on to «والسماء». */
    @Test fun wordsAlreadyReadAreNotTakenAgain() {
        val s = surah("سورة الشمس")
        val a = "بسم الله الرحمن الرحيم والشمس وضحاها والقمر إذا تلاها والسماء وما بناها والأرض وما طحاها".split(" ")
        for (n in 1..a.size) s.feed(a.take(n), false)
        assertTrue(s.log.toString(), AR.norm(s.words[s.pos].txt) == AR.norm("والنهار") && s.errs > 0)
    }

    /** al-Nasr on the phone: «الله» of «نصر الله» left out, the reader went on, and the later
     *  «الله» of «دين الله» was taken for it. */
    @Test fun aWordReadLaterIsNotTheRedOne() {
        val s = surah("سورة النصر")
        val a = "بسم الله الرحمن الرحيم إذا جاء نصر ورأيت الناس يدخلون في دين الله".split(" ")
        for (n in 1..a.size) s.feed(a.take(n), false)
        assertTrue(s.log.toString(), s.errs > 0 && s.log.none { it.contains("بعد المراجعة") })
    }

    /** Strict recitation on the iPad (17 Dec 2026): Apple heard «جلاها» as «جلا ها» and «إذا
     *  يغشاها» as «لا يخشاها»; the reader read right and must not be held. */
    @Test fun strictForgivesMishearing() {
        val s = Session().apply { strict = true; load(all.first { it.title == "سورة الشمس" }, null); taskStarted() }
        val a = "بسم الله الرحمن الرحيم والشمس وضحاها والقمر إذا تلاها والنهار إذا جلا ها والليل لا يخشاها والسماء وما بناها والأرض وما طحاها".split(" ")
        for (n in 1..a.size) s.feed(a.take(n), n == a.size)
        assertTrue(s.log.toString(), s.errs == 0 && s.pos >= 21)
    }

    /** Strict recitation goes on only past what was read. */
    @Test fun strictNeverSkips() {
        val s = Session().apply { strict = true; load(all.first { it.title == "سورة الشمس" }, null); taskStarted() }
        val a = "بسم الله الرحمن الرحيم والشمس وضحاها والقمر إذا والنهار إذا جلاها والليل إذا يغشاها".split(" ")
        for (n in 1..a.size) s.feed(a.take(n), n == a.size)
        assertTrue(s.log.toString(), AR.norm(s.words[s.pos].txt) == AR.norm("تلاها") && s.words.take(s.pos).none { it.state == com.ahmad.tasmee3.core.WState.MISSED })
    }

    /** A reader who forgets the same stretch and goes straight on, with no break, is still stopped. */
    @Test fun aForgottenStretchIsStillAnError() {
        val s = shams()
        val a = ("بسم الله الرحمن الرحيم والشمس وضحاها والقمر إذا تلاها والنهار إذا جلاها والليل إذا يغشاها والسماء وما بناها والأرض وما طحاها ونفس وما سواها فألهمها فجورها وتقواها " +
            "فدمدم عليهم ربهم بذنبهم فسواها ولا يخاف عقباها").split(" ")
        for (n in 1..a.size) s.feed(a.take(n), n == a.size)
        assertTrue(s.log.toString(), !s.finished && s.errs > 0)
    }

    /** The reader says a red word was read right: what was heard for it is learned, and taken
     *  the next time, in strict recitation too; until they ask the app to forget it. */
    @Test fun learnsWhatTheReaderSaysWasRight() {
        Session.HeardMemory.forget()
        val nas = all.first { it.title == "سورة الناس" }
        fun recite(strict: Boolean = false) = Session().apply { this.strict = strict; load(nas, null); taskStarted() }.also { s ->
            val heard = "بسم الله الرحمن الرحيم قل أعوذ برب الناس ملك الناس إله الناس من شر الفرسان الخناس".split(" ")
            for (n in 1..heard.size) s.feed(heard.take(n), n == heard.size)
        }
        val first = recite()
        val at = first.errAt.single()
        first.forgive(listOf(at))
        assertTrue(Session.HeardMemory.knows(first.words[at].n, "الفرسان"))
        assertTrue(recite().errAt.isEmpty())
        assertTrue(recite(strict = true).errAt.isEmpty())
        Session.HeardMemory.forget()
        assertTrue(recite().errAt.isNotEmpty())
    }
}
