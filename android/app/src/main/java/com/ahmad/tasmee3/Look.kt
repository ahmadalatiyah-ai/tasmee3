package com.ahmad.tasmee3

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathMeasure
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.text
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

// The app's mark, its opening, and titles with honorifics; as in ios/Tasmee3/Look.swift.

/** Eight-pointed star: two squares, one turned 45°. */
private fun star(center: Offset, outer: Float): Path = Path().apply {
    val inner = outer * cos(PI / 4) / cos(PI / 8)
    for (i in 0 until 16) {
        val a = i * PI / 8
        val d = if (i % 2 == 0) outer.toDouble() else inner
        val x = center.x + (d * cos(a)).toFloat()
        val y = center.y + (d * sin(a)).toFloat()
        if (i == 0) moveTo(x, y) else lineTo(x, y)
    }
    close()
}

private val voiceHeights = listOf(0.16f, 0.30f, 0.44f, 0.30f, 0.16f)

/** A voice inside the star. [drawn] and [voice] go 0…1 for the opening. */
@Composable
fun Logo(size: Int, drawn: Float = 1f, voice: Float = 1f, star: Color = Theme.gold, bars: Color = Theme.teal) {
    Canvas(Modifier.size(size.dp)) {
        val s = this.size.width
        val whole = star(center, s * 0.46f)
        val part = if (drawn >= 1f) whole else Path().also { out ->
            PathMeasure().run { setPath(whole, false); getSegment(0f, length * drawn, out, true) }
        }
        if (drawn > 0f) drawPath(part, star, style = Stroke(s * 0.045f, cap = StrokeCap.Round, join = StrokeJoin.Round))
        val w = s * 0.06f
        if (voice > 0f) voiceHeights.forEachIndexed { i, full ->
            val h = s * (0.06f + (full - 0.06f) * voice)
            drawRoundRect(bars, Offset(center.x + (i - 2) * s * 0.105f - w / 2, center.y - h / 2), Size(w, h), CornerRadius(w / 2))
        }
    }
}

/** The opening: the star is drawn, the voice rises in it, then the app shows through. */
@Composable
fun Opening(onDone: () -> Unit) {
    val drawn = remember { Animatable(0f) }
    val voice = remember { Animatable(0f) }
    val name = remember { Animatable(0f) }
    val out = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        launch { drawn.animateTo(1f, tween(650, easing = FastOutSlowInEasing)) }
        launch { delay(400); voice.animateTo(1f, spring(dampingRatio = 0.5f, stiffness = Spring.StiffnessMediumLow)) }
        launch { delay(550); name.animateTo(1f, tween(400)) }
        delay(1350)
        out.animateTo(1f, tween(300))
        onDone()
    }
    Column(
        Modifier.fillMaxSize().alpha(1f - out.value).background(Theme.splash).scale(1f + 0.12f * out.value).clearAndSetSemantics {},
        Arrangement.spacedBy(14.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        Logo(132, drawn.value, voice.value, Color(0xFFE9C46A), Color(0xFF7FD8BE))
        Text("تسميع", Modifier.alpha(name.value), color = Theme.onTeal, fontFamily = Theme.amiri, fontWeight = FontWeight.Bold, fontSize = 40.sp)
    }
}

/** Faint stars behind a card. */
fun Modifier.ornament(): Modifier = drawBehind {
    val s = 46.dp.toPx()
    for (row in 0..(size.height / s).toInt() + 1) for (col in 0..(size.width / s).toInt() + 1)
        drawPath(star(Offset(col * s, row * s), s / 2), Color.White.copy(alpha = 0.06f), style = Stroke(1.dp.toPx()))
}

private val honorifics = listOf(
    "صلى الله عليه وآله وسلم" to listOf("صلى الله عليه", "وآله وسلم"),
    "عليه السلام" to listOf("عليه", "السلام"),
    "عليها السلام" to listOf("عليها", "السلام"),
    "عليهم السلام" to listOf("عليهم", "السلام"),
)

/** The title cut at its honorifics; those come as two lines. */
private fun titleParts(s: String): List<List<String>> {
    for ((phrase, lines) in honorifics) {
        val at = s.indexOf(phrase)
        if (at < 0) continue
        val a = s.substring(0, at).trim()
        val b = s.substring(at + phrase.length).trim()
        return (if (a.isEmpty()) emptyList() else titleParts(a)) + listOf(lines) + (if (b.isEmpty()) emptyList() else titleParts(b))
    }
    return listOf(listOf(s))
}

/**
 * A title with «صلى الله عليه وآله وسلم» and «عليه السلام» written small, one word over the
 * other, as in print. (The ready-made ﷺ character leaves out «وآله».) A name must not be
 * cut short: a long title is written smaller instead.
 */
@Composable
fun TitleText(title: String, size: Float, modifier: Modifier = Modifier, weight: FontWeight = FontWeight.Normal, ui: Boolean = false, color: Color = LocalContentColor.current) {
    val parts = remember(title) { titleParts(title) }
    SubcomposeLayout(modifier.clearAndSetSemantics { contentDescription = title; text = AnnotatedString(title) }) { c ->
        val scales = listOf(1f, 0.88f, 0.76f, 0.66f, 0.56f)
        for (k in scales) {
            val row = subcompose(k) { TitleRow(parts, size * k, weight, ui, color) }.first()
            if (k == scales.last() || row.maxIntrinsicWidth(Constraints.Infinity) <= c.maxWidth) {
                val p = row.measure(c.copy(minWidth = 0, minHeight = 0))
                return@SubcomposeLayout layout(maxOf(p.width, c.minWidth), maxOf(p.height, c.minHeight)) { p.placeRelative(0, (maxOf(p.height, c.minHeight) - p.height) / 2) }
            }
        }
        layout(0, 0) {}
    }
}

@Composable
private fun TitleRow(parts: List<List<String>>, size: Float, weight: FontWeight, ui: Boolean, color: Color) {
    val small = size * if (ui) 0.53f else 0.46f
    Row(horizontalArrangement = Arrangement.spacedBy((size * 0.2f).dp), verticalAlignment = Alignment.CenterVertically) {
        for (p in parts) {
            if (p.size == 1) Text(p[0], color = color, fontFamily = if (ui) null else Theme.amiri, fontWeight = weight, fontSize = size.sp,
                lineHeight = (size * if (ui) 1.3f else 1.45f).sp, maxLines = 1, softWrap = false)
            else Column(horizontalAlignment = Alignment.CenterHorizontally) {
                val line = with(LocalDensity.current) { (small * 1.09f).sp.toDp() }
                for (l in p) Text(l, Modifier.height(line).wrapContentHeight(unbounded = true), color = color.copy(alpha = 0.85f), fontFamily = Theme.amiri,
                    fontWeight = FontWeight.Bold, fontSize = small.sp, maxLines = 1, softWrap = false)
            }
        }
    }
}
