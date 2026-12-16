package com.ahmad.tasmee3.core

/** Arabic normalisation and fuzzy word matching. Keep in step with ios/Tasmee3/Arabic.swift. */
object AR {
    private fun isDia(c: Char): Boolean {
        val v = c.code
        return v in 0x064B..0x065F || v == 0x0670 || v == 0x0640 || v in 0x06D6..0x06ED || v in 0x08F0..0x08F2
    }

    /** Removes diacritics only, keeps spaces and letters (used for speech hints). */
    fun stripDiacritics(s: String): String = s.filterNot { isDia(it) }

    fun norm(s: String): String {
        // The recogniser may write the letter «ألف» of «الم» as the number ("1000 لام ميم").
        if (s == "1000" || s == "١٠٠٠") return "الف"
        val out = StringBuilder()
        for (u in s) {
            if (isDia(u)) continue
            val c = when (u) {
                'أ', 'إ', 'آ', 'ٱ' -> 'ا'
                'ى' -> 'ي'
                'ة' -> 'ه'
                'ؤ' -> 'و'
                'ئ' -> 'ي'
                else -> u
            }
            if (c.code in 0x0621..0x064A) out.append(c)
        }
        if (out.length >= 3 && (out.last() == 'ا' || out.last() == 'ي')) out[out.length - 1] = 'ا'
        return out.toString()
    }

    fun lev(x: String, y: String): Int {
        val m = x.length
        val n = y.length
        if (m == 0) return n
        if (n == 0) return m
        var p = IntArray(n + 1) { it }
        for (i in 1..m) {
            val c = IntArray(n + 1)
            c[0] = i
            for (j in 1..n) {
                c[j] = minOf(p[j] + 1, c[j - 1] + 1, p[j - 1] + if (x[i - 1] == y[j - 1]) 0 else 1)
            }
            p = c
        }
        return p[n]
    }

    private fun collapse(s: String): String {
        val out = StringBuilder()
        for (ch in s) if (out.isEmpty() || out.last() != ch) out.append(ch)
        return out.toString()
    }

    private fun ph(s: String) = collapse(s.replace('ظ', 'ض'))

    private fun sk(s: String) = collapse(s.filter { it != 'ا' })

    private fun cr(x0: String): String {
        var x = x0
        if (x.length >= 4 && x.startsWith("ال")) x = x.drop(2)
        if (x.endsWith("ه")) x = x.dropLast(1)
        if (x.length > 4) {
            if (x.endsWith("تا")) x = x.dropLast(2)
            else if (x.endsWith("ت")) x = x.dropLast(1)
        }
        return x
    }

    private val groups = listOf("قغك", "سصث", "تط", "ذزظض", "حخ")

    /** The Qur'an only: letters the recogniser mixes up in recitation, as one
     *  («تنذر» heard «تنظر» or «تنزلهم», «أشقاها» heard «عشقها», «جلاها» heard «جاءها»). */
    fun foldQuran(s: String): String = collapse(s.map { c ->
        when (c) {
            'ذ', 'ظ', 'ض' -> 'ز'
            'ص', 'ث' -> 'س'
            'ط' -> 'ت'
            'ع', 'ء' -> 'ا'
            else -> c
        }
    }.joinToString(""))

    /** The Qur'an only: the same word once those letters are folded, or a long word whose
     *  first four letters are right and that is at most two letters off («لتنذر» heard «لتنزيل»). */
    fun sameQuran(a: String, b: String): Boolean {
        val fa = foldQuran(a); val fb = foldQuran(b)
        if (fa == fb || same(fa, fb)) return true
        if (fa.length < 5 || fb.length < 5 || kotlin.math.abs(fa.length - fb.length) > 2 || fa.take(4) != fb.take(4)) return false
        return lev(fa, fb) <= 2
    }

    private fun same0(a0: String, b0: String): Boolean {
        if (a0.isEmpty() || b0.isEmpty()) return false
        val a = ph(a0)
        val b = ph(b0)
        val al = a.length
        val bl = b.length
        if (minOf(al, bl) >= 2 && (a == "ا$b" || b == "ا$a")) return true
        if (bl >= 5 && sk(a) == sk(b) && sk(b).length >= 3) return true
        val t = if (bl <= 2) 0 else if (bl <= 6) 1 else 2
        if (bl == 3 && a.first() != b.first()) return false
        if (lev(a, b) <= t) return true
        if (bl >= 5 && sk(b).length >= 4 && lev(sk(a), sk(b)) <= 1) return true
        if (al >= 4 && bl >= 6 && bl > al && bl - al <= 3 && b.endsWith(a)) return true
        if (bl >= 4 && al >= 6 && al > bl && al - bl <= 3 && a.endsWith(b)) return true
        val ca = cr(a)
        val cb = cr(b)
        if (ca.length < 3 || cb.length < 3) return false
        if (ca == cb) return true
        if (cb.length >= 4 && (ca == "ا$cb" || cb == "ا$ca")) return true
        if (cb.length >= 4 && lev(ca, cb) <= 1) {
            if (ca.first() == cb.first()) return true
            if (groups.any { ca.first() in it && cb.first() in it }) return true
        }
        return false
    }

    private val spRegex = Regex("^(?:و+ا?|ف)(?=.{3})")

    private fun sp(x: String) = spRegex.replaceFirst(x, "")

    private fun subs(h: String, e: String): Boolean {
        var i = 0
        for (c in e) if (i < h.length && c == h[i]) i++
        return i == h.length
    }

    /** [a] = heard (normalised), [b] = expected (normalised). */
    fun same(a: String, b: String): Boolean {
        if (same0(a, b)) return true
        if (a.isEmpty() || b.isEmpty()) return false
        val x = sp(a)
        val y = sp(b)
        if ((x != a || y != b) && x.length >= 2 && y.length >= 3 && same0(x, y)) return true
        return y.length >= 5 && x.length >= 3 && y.length - x.length <= 2 && x.first() == y.first() && subs(x, y)
    }

    /** Words in a line the way Session.load counts them (brackets and empty tokens left out). */
    /** In the Qur'an the letters that open some surahs count one word for each letter. */
    fun wordCount(line: String, quran: Boolean = false): Int {
        val ws = line.replace('[', ' ').replace(']', ' ').split(' ', '\n', '\t').filter { norm(it).isNotEmpty() }
        val l = if (quran) ws.firstOrNull()?.let { openingLetters(it) } else null
        return ws.size + (l?.size?.minus(1) ?: 0)
    }

    /** The names of the letters if [word] is a surah's opening letters: written bare, with no
     *  diacritics, in the plain text («الم», not «أَلَمْ»). */
    fun openingLetters(word: String): List<String>? = if (stripDiacritics(word) == word) letters[norm(word)] else null

    /** The letters that open 29 surahs («الٓمٓ», «كٓهيعٓصٓ»…), as they are read: each letter by
     *  its name. Only these are taken, never the letters said as one word. Keyed by [norm]. */
    val letters: Map<String, List<String>> = mapOf(
        "الم" to listOf("ألف", "لام", "ميم"), "المص" to listOf("ألف", "لام", "ميم", "صاد"), "الر" to listOf("ألف", "لام", "را"),
        "المر" to listOf("ألف", "لام", "ميم", "را"), "كهيعص" to listOf("كاف", "ها", "يا", "عين", "صاد"), "طه" to listOf("طا", "ها"),
        "طسم" to listOf("طا", "سين", "ميم"), "طس" to listOf("طا", "سين"), "يس" to listOf("يا", "سين"), "ص" to listOf("صاد"),
        "حم" to listOf("حا", "ميم"), "عسق" to listOf("عين", "سين", "قاف"), "ق" to listOf("قاف"), "ن" to listOf("نون"),
    )

    private val letterNames = letters.values.flatten().toSet()
    fun isLetterName(txt: String) = txt in letterNames

    /** A letter's name as the recogniser may write it: «را», «راء» or the letter alone
     *  (for the opening letters only, see Session.same). */
    fun sameLetter(heard: String, name: String): Boolean =
        name in setOf("را", "ها", "يا", "طا", "حا") && (heard == name + "ء" || heard == name.take(1))
}

private val arabicDigits = "٠١٢٣٤٥٦٧٨٩"

/** Arabic-Indic digits for numbers shown in the interface. */
fun arNum(n: Int): String = n.toString().map { if (it in '0'..'9') arabicDigits[it - '0'] else it }.joinToString("")
