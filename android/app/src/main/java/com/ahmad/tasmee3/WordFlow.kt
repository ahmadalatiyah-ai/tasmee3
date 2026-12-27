package com.ahmad.tasmee3

import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.layout.size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import com.ahmad.tasmee3.core.arNum
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.WState
import com.ahmad.tasmee3.core.Word

/**
 * Words in wrapping lines from the right. Like a printed page, every line but the last
 * reaches both edges (up to [maxStretch] extra per gap).
 */
@Composable
/** [fit]: one line only as wide as its words (the basmala), not the whole width.
 *  [centered]: each line in the middle, unstretched (the half of a verse). */
fun WordFlow(modifier: Modifier = Modifier, spacing: Dp = 7.dp, lineSpacing: Dp = 2.dp, maxStretch: Dp = 26.dp, fit: Boolean = false, centered: Boolean = false,
    /** The words are one whole line, already chosen: never wrapped, and stretched to both edges. */
    whole: Boolean = false, content: @Composable () -> Unit) {
    Layout(content, modifier) { measurables, constraints ->
        val gap = spacing.roundToPx()
        val words = measurables.map { it.measure(Constraints()) }
        val full = constraints.maxWidth
        val rows = mutableListOf<IntRange>()
        var start = 0
        var x = 0
        words.forEachIndexed { i, w ->
            if (!whole && i > start && x + w.width > full) { rows.add(start until i); start = i; x = 0 }
            x += w.width + gap
        }
        if (start < words.size) rows.add(start until words.size)
        val width = if (fit && rows.size == 1) minOf(full, maxOf(0, words.sumOf { it.width } + gap * (words.size - 1))) else full
        val heights = rows.map { r -> r.maxOf { words[it].height } }
        val between = lineSpacing.roundToPx()
        layout(width, heights.sum() + between * maxOf(rows.size - 1, 0)) {
            var y = 0
            rows.forEachIndexed { n, r ->
                val gaps = r.count() - 1
                var extra = 0f
                if (!centered && (n < rows.size - 1 || whole) && gaps > 0) {
                    val left = width - r.sumOf { words[it].width } - gap * gaps
                    // (A line measured a hair too long is drawn a little closer.)
                    extra = ((if (whole) left else maxOf(left, 0)).toFloat() / gaps).coerceAtMost(maxStretch.toPx())
                }
                var at = if (centered) maxOf(width - r.sumOf { words[it].width } - gap * gaps, 0) / 2f else 0f
                for (i in r) {
                    words[i].placeRelative(at.toInt(), y)
                    at += words[i].width + gap + extra
                }
                y += heights[n] + between
            }
        }
    }
}

/**
 * One word. The real text is always laid out, only invisible while covered, and the cover is
 * drawn over it: uncovering a word cannot move anything around it.
 */
@Composable
fun WordView(
    word: Word, isCursor: Boolean, hint: Boolean, peek: Boolean, weak: Boolean,
    size: Float, tashkeel: Boolean, modifier: Modifier = Modifier, tint: Color? = null,
    /** Read, but kept covered until its segment is finished («الجملة كاملة»). */
    hold: Boolean = false,
    /** The Qur'an's font (Settings.quranFont). */
    quranFont: String = "khatt",
    /** Got wrong time after time: red until read right on three days. */
    chronic: Boolean = false,
    /** In the mushaf's pages: the word as its page's font draws it, and that font. */
    glyph: String? = null, glyphFont: FontFamily? = null,
) {
    val fontSize = with(LocalDensity.current) { size.dp.toSp() }
    val held = hold && !peek && word.state == WState.SHOWN
    val covered = held || (!peek && (word.state == WState.HIDDEN || word.state == WState.BAD))
    val letter = hint && !held
    val cover by animateFloatAsState(if (covered) 1f else 0f, tween(180), label = "cover")
    // Reading from the open text: every word in full colour, read or not.
    val color = if (peek) when (word.state) {
        WState.BAD -> Theme.red
        WState.MISSED -> Theme.orange
        else -> Theme.ink
    } else when (word.state) {
        // (Passed in red: said as another word and never read right, in a du'a, not strict.)
        WState.SHOWN -> if (word.wrong) Theme.red else tint ?: if (word.revealed) Theme.ink.copy(alpha = 0.55f) else Theme.ink
        WState.SKIPPED -> tint ?: Theme.optional
        WState.MISSED -> Theme.orange
        WState.BAD -> Theme.red
        WState.HIDDEN -> if (chronic) Theme.red.copy(alpha = 0.6f) else if (weak) Theme.weakInk.copy(alpha = 0.5f) else Theme.ink.copy(alpha = 0.28f)
    }
    // What the colour says, in words (TalkBack); a line under the word says it to who can't tell the colours.
    val mark = if (word.state == WState.BAD || (word.wrong && word.state == WState.SHOWN)) "خطأ" else if (word.state == WState.MISSED) "لم تُسمع" else ""
    val coverColor = when {
        held -> Theme.teal.copy(alpha = 0.25f)
        word.state == WState.BAD -> Theme.red.copy(alpha = 0.5f)
        isCursor -> Theme.teal.copy(alpha = 0.6f)
        chronic -> Theme.redLine
        weak -> Theme.weakBg
        else -> Theme.box
    }
    Row(modifier.height((size * if (glyph != null) 1.6f else 1.7f).dp), verticalAlignment = Alignment.CenterVertically) {
        if (word.open) Bracket("[")
        Box(
            Modifier.padding(horizontal = if (glyph != null) 0.dp else 2.dp)
                .then(if (covered) Modifier.clearAndSetSemantics {} else if (mark.isNotEmpty()) Modifier.semantics { stateDescription = mark } else Modifier)
                .then(if (peek && isCursor) Modifier.drawBehind {
                    val x = 5.dp.toPx()
                    val h = this.size.height * 0.9f
                    drawRoundRect(Theme.bandWord, Offset(-x, (this.size.height - h) / 2), Size(this.size.width + 2 * x, h), CornerRadius(8.dp.toPx()))
                } else if (!peek && (weak || chronic) && !covered && word.state == WState.SHOWN) Modifier.background(if (chronic) Theme.redBg else Theme.weakBg.copy(alpha = 0.6f), RoundedCornerShape(6.dp)) else Modifier),
            Alignment.Center,
        ) {
            Plain(glyph ?: word.display(quranFont == "amiri").let { if (tashkeel) it else AR.stripDiacritics(it) }, color = color,
                fontFamily = if (glyph != null) glyphFont else if (word.shown.isEmpty()) Theme.amiri else Theme.quran(quranFont), fontSize = fontSize,
                textDecoration = if (mark.isNotEmpty() && Theme.noColor) TextDecoration.Underline else null,
                maxLines = 1, softWrap = false, modifier = Modifier.wrapContentHeight(unbounded = true).alpha(1f - cover))
            if (cover > 0f) Box(
                Modifier.matchParentSize().alpha(cover), Alignment.Center,
            ) {
                Box(
                    Modifier.fillMaxWidth().height((size * if (letter) 1.1f else 0.4f).dp)
                        .background(coverColor, RoundedCornerShape(if (letter) 7.dp else (size * 0.2f).dp)),
                    Alignment.Center,
                ) {
                    if (letter) Plain(AR.stripDiacritics(word.txt).take(1), color = Theme.soft, fontFamily = Theme.amiri, fontSize = fontSize * 0.75f,
                        modifier = Modifier.wrapContentHeight(unbounded = true))
                }
            }
            if (isCursor && !covered && !peek) Box(Modifier.matchParentSize(), Alignment.BottomCenter) {
                Box(Modifier.offset(y = (-2).dp).fillMaxWidth().height(3.dp).background(Theme.teal, RoundedCornerShape(2.dp)))
            }
        }
        if (word.close) Bracket("]")
    }
}

@Composable
private fun Bracket(b: String) = Plain(b, color = Theme.optional, fontSize = with(LocalDensity.current) { 24.dp.toSp() }, modifier = Modifier.padding(horizontal = 2.dp))

/** The ayah's number in a round ornamented sign, in the ink of the text, as in printed mushafs;
 *  drawn as on iOS (AyahRing in ReadingParts.swift). */
@Composable
fun AyahMark(n: Int, size: Float) {
    val ink = Theme.ink
    val digits = with(LocalDensity.current) { (size * if (n >= 100) 0.4f else 0.5f).dp.toSp() }
    val d = (size * 1.18f).dp
    Box(Modifier.height((size * 1.7f).dp).semantics { contentDescription = "الآية ${arNum(n)}" }, contentAlignment = Alignment.Center) {
        Box(Modifier.size(d).drawBehind {
            val stroke = Stroke(maxOf(0.9f, size / 30f).dp.toPx())
            val c = center
            val r = minOf(this.size.width, this.size.height) / 2 * 0.8f
            val color = ink.copy(alpha = 0.8f)
            drawCircle(color, r, c, style = stroke)
            drawCircle(color, r * 0.8f, c, style = stroke)
            val l = r * 0.22f
            for (dy in listOf(-1f, 1f)) {
                val y = c.y + dy * (r + l * 0.55f)
                drawOval(color, Offset(c.x - l * 1.3f, y - l * 0.7f), Size(l * 1.2f, l * 1.4f), style = stroke)
                drawOval(color, Offset(c.x + l * 0.1f, y - l * 0.7f), Size(l * 1.2f, l * 1.4f), style = stroke)
            }
            for (dx in listOf(-1f, 1f)) {
                val x = c.x + dx * (r + l * 0.5f)
                drawOval(color, Offset(x - l * 0.3f, c.y - l * 0.3f), Size(l * 0.6f, l * 0.6f), style = stroke)
            }
        }, contentAlignment = Alignment.Center) {
            Plain(arNum(n), color = ink, fontFamily = Theme.amiri, fontWeight = FontWeight.Bold, fontSize = digits, softWrap = false,
                modifier = Modifier.offset(y = (size * 0.03f).dp))
        }
    }
}

@Composable
fun SegMark(n: Int) {
    // Where a segment starts (lines joined or apart), its number small and faint, never read.
    Text(arNum(n), color = Theme.faint, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.clearAndSetSemantics { })
}

@Composable
fun LineNote(text: String) {
    // An instruction or narration above a line (see TextItem.notes): small and grey, never read.
    Plain(text, color = Theme.sub, fontSize = 15.sp, lineHeight = 22.sp, modifier = Modifier.fillMaxWidth().padding(top = 4.dp, bottom = 10.dp))
}

/** The name of a surah where it begins inside a juz'. */
@Composable
fun SurahHead(title: String, framed: Boolean = false) {
    // In the mushaf's pages: the name in a band across the page, a frame within a frame with a
    // medallion at each end, as printed mushafs head a surah.
    if (framed) {
        val ink = Theme.ink.copy(alpha = 0.75f)
        Row(Modifier.fillMaxWidth().padding(vertical = 4.dp).border(1.6.dp, ink).padding(3.dp).border(1.dp, ink, RoundedCornerShape(4.dp))
            .padding(horizontal = 10.dp, vertical = 6.dp).semantics { heading() }, verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(26.dp).border(1.dp, ink, CircleShape).padding(7.dp).border(1.dp, ink, CircleShape))
            Plain(title, Modifier.weight(1f), color = Theme.ink, fontFamily = Theme.amiri, fontWeight = FontWeight.Bold, fontSize = 19.sp, textAlign = TextAlign.Center, maxLines = 1)
            Box(Modifier.size(26.dp).border(1.dp, ink, CircleShape).padding(7.dp).border(1.dp, ink, CircleShape))
        }
        return
    }
    Box(Modifier.fillMaxWidth().padding(top = 6.dp, bottom = 12.dp).border(1.2.dp, Theme.gold.copy(alpha = 0.6f), RoundedCornerShape(12.dp))
        .padding(vertical = 8.dp), contentAlignment = Alignment.Center) {
        Plain(title, color = Theme.teal, fontFamily = Theme.amiri, fontWeight = FontWeight.Bold, fontSize = 22.sp)
    }
}
