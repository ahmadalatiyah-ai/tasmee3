package com.ahmad.tasmee3

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.view.HapticFeedbackConstants
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.animateScrollBy
import kotlin.math.roundToInt
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.Word
import com.ahmad.tasmee3.core.WState
import com.ahmad.tasmee3.core.arNum
import kotlinx.coroutines.delay

/** Reading a text from memory: covered words that show as they are read right. */
@Composable
fun ReadingScreen(model: AppModel, item: TextItem) {
    val s = model.live.now
    val set = model.settings
    val context = LocalContext.current
    val weak = remember(item.title, model.progress.weakVersion, set.highlightWeak) {
        if (set.highlightWeak) model.progress.weak(item.title) else emptySet()
    }
    var ranging by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    var suggesting by remember { mutableStateOf(false) }
    var reporting by remember { mutableStateOf<Word?>(null) }
    val view = LocalView.current

    ErrorBuzz(s.errs, set.haptics, set.errorTone)
    DisposableEffect(model.speech.listening) {
        view.keepScreenOn = model.speech.listening
        onDispose { view.keepScreenOn = false }
    }

    Column(Modifier.fillMaxSize().background(Theme.bg).readable().statusBarsPadding().navigationBarsPadding()) {
        Row(Modifier.padding(horizontal = 16.dp, vertical = 6.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            RoundButton(Icons.AutoMirrored.Filled.ArrowBack, "رجوع") { model.leave() }
            TitleText(item.title, 18f, Modifier.weight(1f), FontWeight.Bold, ui = true)
            if (model.hadith == null) RoundButton(if (set.joined) Icons.Filled.Menu else Icons.AutoMirrored.Filled.List,
                if (set.joined) "اعرض كل مقطع وحده" else "اجعل الأسطر متصلة") { set.joined = !set.joined }
            Box {
                RoundButton(Icons.Filled.MoreVert, "خيارات") { menu = true }
                DropdownMenu(menu, { menu = false }, shape = RoundedCornerShape(14.dp), containerColor = Theme.box) {
                    DropdownMenuItem({ Text("مراجعة القراءة", color = Theme.ink) }, { menu = false; model.show(Screen.RESULT) })
                    model.hadith?.let { h -> DropdownMenuItem({ Text("مشاركة الرواية", color = Theme.ink) }, { menu = false; ShareCard.share(context, h) }) }
                    if (model.hadith == null) DropdownMenuItem({ Text("اختبرني في هذا النص", color = Theme.ink) }, { menu = false; model.openQuiz(model.range) })
                    DropdownMenuItem({ Text("اقتراح أو مشكلة", color = Theme.ink) }, { menu = false; suggesting = true })
                }
            }
        }
        Bar(if (s.words.isEmpty()) 0f else s.pos.toFloat() / s.words.size, Theme.box, Modifier.padding(horizontal = 16.dp).fillMaxWidth())
        Row(Modifier.padding(horizontal = 16.dp, vertical = 10.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            Badge("أخطاء ${arNum(s.errs)}", Theme.red, Theme.redBg)
            if (s.missedCount > 0) Badge("لم تُسمع ${arNum(s.missedCount)}", Theme.orange, Theme.orangeBg)
            s.accuracy?.let { Badge("دقة ${arNum(it)}٪", Theme.tealSoft, Theme.tealBg) }
            Spacer(Modifier.weight(1f))
            model.scopeLabel?.let { Text(it, color = Theme.weakInk, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, maxLines = 1) }
            Text("${arNum(s.pos)}/${arNum(s.words.size)}", color = Theme.sub, fontSize = 13.sp)
        }
        TextArea(model, item, weak, Modifier.weight(1f)) { reporting = it }
        Spacer(Modifier.fillMaxWidth().height(1.dp).background(Theme.hairline))
        Column(Modifier.padding(top = 10.dp, bottom = 8.dp), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
            Column(Modifier.padding(horizontal = 16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                val status = if (!model.speech.listening && model.speech.status.isNotEmpty()) model.speech.status else s.message
                Text(status, color = Theme.sub, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.height(22.dp))
                // Always reserve this line so the text above doesn't move while reading.
                Text(if (s.heardNow.isEmpty()) " " else "سُمع: ${s.heardNow}", color = Theme.tealSoft.copy(alpha = 0.8f),
                    fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.height(20.dp))
            }
            // In sight once the mic stops, so it isn't missed in the menu.
            if (!model.speech.listening && s.pos > 0 && s.words.isNotEmpty()) {
                Row(Modifier.padding(horizontal = 16.dp).fillMaxWidth().height(40.dp).clip(RoundedCornerShape(50)).background(Theme.tealBg)
                    .clickable(role = Role.Button) { model.show(Screen.RESULT) }, Arrangement.Center, Alignment.CenterVertically) {
                    Text("مراجعة القراءة", color = Theme.teal, fontSize = 14.5.sp, fontWeight = FontWeight.Bold)
                    if (s.errs > 0) Text("أخطاء ${arNum(s.errs)}", color = Theme.red, fontSize = 12.5.sp, fontWeight = FontWeight.Bold,
                        modifier = Modifier.padding(start = 8.dp).clip(RoundedCornerShape(50)).background(Theme.redBg).padding(horizontal = 7.dp, vertical = 2.dp))
                }
            }
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 10.dp), Arrangement.spacedBy(5.dp)) {
                Box(Modifier.tourTarget(model, "chip.peek")) { Chip(if (model.peek) "إخفاء الكل" else "إظهار الكل", model.peek, 12, painterResource(R.drawable.ic_eye)) { model.peek = !model.peek } }
                Box(Modifier.tourTarget(model, "chip.hint")) { Chip("تلميح", model.hint, 12) { model.hint = !model.hint } }
                Chip("اكشف الجملة", false, 12) { model.revealSentence() }
                if (model.hadith == null) Box(Modifier.tourTarget(model, "chip.range")) { Chip("النطاق", model.range != null, 12) { ranging = true } }
            }
            Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                SideButton("إعادة", rememberVectorPainter(Icons.Filled.Refresh)) { model.startOver() }
                Box(Modifier.tourTarget(model, "mic")) { MicButton(model.speech) }
                Box(Modifier.tourTarget(model, "reveal")) { SideButton("اكشف الكلمة", painterResource(R.drawable.ic_eye)) { model.revealWord() } }
            }
        }
    }
    if (ranging) RangeSheet(model, item) { ranging = false }
    if (suggesting) SuggestSheet(model.outbox) { suggesting = false }
    reporting?.let { ReportSheet(model.outbox, item.title, it) { reporting = null } }
}

/** A buzz and a sound, each if wanted, when the number of errors grows. */
@Composable
fun ErrorBuzz(errs: Int, on: Boolean, sound: Boolean) {
    val view = LocalView.current
    var seen by remember { mutableIntStateOf(errs) }
    LaunchedEffect(errs) {
        if (on && errs > seen) view.performHapticFeedback(
            if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.REJECT else HapticFeedbackConstants.LONG_PRESS)
        if (sound && errs > seen) Tone.error(view.context)
        seen = errs
    }
}

@Composable
fun SuccessBuzz(key: Any, on: Boolean) {
    val view = LocalView.current
    LaunchedEffect(key) { if (on && Build.VERSION.SDK_INT >= 30) view.performHapticFeedback(HapticFeedbackConstants.CONFIRM) }
}

@Composable
private fun Badge(text: String, color: Color, ground: Color) = Text(text, color = color, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold,
    modifier = Modifier.background(ground, RoundedCornerShape(9.dp)).padding(horizontal = 9.dp, vertical = 3.dp))

/** Where the cursor word is on screen; a plain holder, so scrolling doesn't redraw the text. */
private class CursorSpot { var id = -1; var top = 0f; var bottom = 0f }

@Composable
private fun TextArea(model: AppModel, item: TextItem, weak: Set<Int>, modifier: Modifier, onReport: (Word) -> Unit) {
    var held by remember { mutableIntStateOf(-1) }
    val s = model.live.now
    val set = model.settings
    // With «الجملة كاملة», the segment being read stays covered until it is finished.
    val holdSeg = if (set.bySentence) s.words.getOrNull(s.pos)?.seg else null
    val segments: List<IntRange> = remember(s.title, model.segs) {
        s.words.groupBy { it.seg }.values.map { it.first().id..it.last().id }
    }
    // «الأسطر متصلة»: segments run on in one paragraph, broken only where a segment has a note
    // or a surah begins, and every so often in a long text so it is still laid out a part at a time.
    val joined = set.joined && model.hadith == null
    val rows: List<List<IntRange>> = remember(segments, joined) {
        if (!joined) segments.map { listOf(it) } else {
            val out = mutableListOf<MutableList<IntRange>>()
            var words = 0
            for (r in segments) {
                val si = s.words.getOrNull(r.first)?.seg ?: -1
                // A surah's basmala stands on its own, in the middle, as in the mushaf; the ayah after it starts afresh.
                val basmala = item.marks?.getOrNull(si) == 0
                val after = out.lastOrNull()?.let { g -> g.size == 1 && item.marks?.getOrNull(s.words.getOrNull(g[0].first)?.seg ?: -1) == 0 } ?: false
                val breaks = !item.notes?.getOrNull(si).isNullOrEmpty() || !item.heads?.getOrNull(si).isNullOrEmpty() || basmala || after
                if (out.isEmpty() || breaks || words >= 120) { out += mutableListOf(r); words = 0 } else out.last() += r
                words += r.count()
            }
            out
        }
    }
    val list = remember(rows) { LazyListState(maxOf(0, rows.indexOfFirst { g -> g.any { s.cursor in it } })) }
    val spot = remember { CursorSpot() }
    var top by remember { mutableStateOf(0f) }
    var height by remember { mutableIntStateOf(0) }
    val cursor = s.cursor

    // Scroll only when the cursor has left the comfortable part of the screen, so the text
    // stays still while a page is being read.
    LaunchedEffect(cursor, height, rows) {
        if (height == 0) return@LaunchedEffect
        delay(60)
        if (spot.id != cursor) {
            val seg = rows.indexOfFirst { g -> g.any { cursor in it } }
            if (seg < 0) return@LaunchedEffect
            if (list.layoutInfo.visibleItemsInfo.none { it.index == seg }) list.scrollToItem(seg)
            delay(60)
            if (spot.id != cursor) return@LaunchedEffect
        }
        if (spot.top - top >= 0 && spot.bottom - top <= height * 0.8f) return@LaunchedEffect
        list.animateScrollBy(spot.top - top - height * 0.25f, tween(350))
    }

    LazyColumn(
        modifier.fillMaxWidth().onGloballyPositioned { top = it.positionInRoot().y; height = it.size.height }
            .pinchToSize(set),
        state = list, contentPadding = PaddingValues(horizontal = 18.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        // Above the first segment, inside its row, so that a row's number stays its segment's.
        itemsIndexed(rows, key = { _, g -> g.first().first }) { n, group ->
            if (n == 0) model.hadith?.let { Text(it.by, color = Theme.teal, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(bottom = 8.dp)) }
            val now = model.live.now
            val first = now.words.getOrNull(group.first().first)?.seg ?: -1
            item.heads?.getOrNull(first)?.takeIf { it.isNotEmpty() }?.let { SurahHead(it) }
            item.notes?.getOrNull(first)?.takeIf { it.isNotEmpty() }?.let { LineNote(it) }
            // The basmala at the head of a surah (al-Fatiha's is its first ayah, numbered): in the middle, framed, still read.
            val basmala = group.size == 1 && item.marks?.getOrNull(first) == 0
            BasmalaFrame(basmala, set.fontSize.toFloat()) {
            WordFlow((if (basmala) Modifier else Modifier.fillMaxWidth()).then(if (model.peek && !joined && !basmala && cursor in group.first()) Modifier.drawBehind {
                val x = 10.dp.toPx()
                val y = 3.dp.toPx()
                drawRoundRect(Theme.band, Offset(-x, -y), Size(size.width + 2 * x, size.height + 2 * y), CornerRadius(12.dp.toPx()))
            } else Modifier), lineSpacing = if (item.marks == null) (model.settings.fontSize * 0.42f).dp else 2.dp, fit = basmala) {
              for (range in group) {
                val si = now.words.getOrNull(range.first)?.seg ?: -1
                val mark = item.marks?.getOrNull(si) ?: 0
                // Where each segment starts, small and faint, so «النطاق» can still be found;
                // the Qur'an has its ayah numbers instead.
                if (joined && item.marks == null) SegMark(si + 1)
                for (i in range) if (i < now.words.size && !now.words[i].glue) {
                    // A word written together with this one on screen: shown as one, covered
                    // until both are read, and marked as the next word while either is.
                    var w: Word = now.words[i]
                    var atCursor = i == cursor
                    var j = i + 1
                    while (j < now.words.size && now.words[j].glue) {
                        val g = now.words[j]
                        atCursor = atCursor || j == cursor
                        w = when {
                            g.state == WState.BAD || w.state == WState.BAD -> w.copy(state = WState.BAD)
                            g.state == WState.HIDDEN -> w.copy(state = WState.HIDDEN)
                            g.state == WState.MISSED -> w.copy(state = WState.MISSED)
                            else -> w
                        }
                        if (g.wrong) w = w.copy(wrong = true)
                        j++
                    }
                    Box(Modifier.pointerInput(i) { detectTapGestures(onLongPress = { held = i }) }) {
                    if (held == i) DropdownMenu(true, { held = -1 }, shape = RoundedCornerShape(14.dp), containerColor = Theme.box) {
                        DropdownMenuItem({ Text("إبلاغ عن الكلمة", color = Theme.ink) }, { held = -1; onReport(w) })
                    }
                    WordView(w, atCursor, model.hint, model.peek, w.gid in weak, set.fontSize.toFloat(), set.tashkeel,
                        if (atCursor) Modifier.onGloballyPositioned {
                            spot.id = i; spot.top = it.positionInRoot().y; spot.bottom = spot.top + it.size.height
                        } else Modifier,
                        hold = w.seg == holdSeg && !w.prior && !w.revealed, quranFont = set.quranFont)
                    }
                }
                // The ayah's number, as in the mushaf: always shown, never read.
                if (mark > 0) AyahMark(mark, set.fontSize.toFloat())
              }
            }
            }
        }
        model.hadith?.let { item("src") { Text(it.src, color = Theme.sub, fontSize = 13.sp) } }
    }
}

/** The basmala in the middle, framed and adorned in gold, when [on]; otherwise [content] as it is. */
@Composable
private fun BasmalaFrame(on: Boolean, size: Float, content: @Composable () -> Unit) {
    if (!on) { content(); return }
    Box(Modifier.fillMaxWidth(), Alignment.Center) {
        Row(Modifier.clip(RoundedCornerShape(18.dp)).background(Theme.gold.copy(alpha = 0.07f))
            .border(1.4.dp, Theme.gold.copy(alpha = 0.7f), RoundedCornerShape(18.dp))
            .padding(4.dp).border(0.8.dp, Theme.gold.copy(alpha = 0.35f), RoundedCornerShape(14.dp))
            .padding(horizontal = 12.dp, vertical = 4.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            val o = with(androidx.compose.ui.platform.LocalDensity.current) { (size * 0.6f).dp.toSp() }
            Text("۞", color = Theme.gold, fontSize = o)
            Box(Modifier.weight(1f, fill = false)) { content() }
            Text("۞", color = Theme.gold, fontSize = o)
        }
    }
}

@Composable
private fun SideButton(text: String, icon: Painter, onClick: () -> Unit) {
    Column(Modifier.width(96.dp).clip(RoundedCornerShape(14.dp)).clickable(onClick = onClick).padding(vertical = 8.dp),
        Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
        Icon(icon, null, tint = Theme.soft, modifier = Modifier.size(22.dp))
        Text(text, color = Theme.soft, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
    }
}

/** Starts and stops listening (asking for the microphone the first time); pulses while it listens. */
@Composable
fun MicButton(speech: SpeechEngine, enabled: Boolean = true) {
    val context = LocalContext.current
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) speech.start() else speech.permissionDenied()
    }
    Box(Modifier.size(84.dp), Alignment.Center) {
        if (speech.listening) {
            val t by rememberInfiniteTransition(label = "pulse").animateFloat(0f, 1f,
                infiniteRepeatable(tween(1600, easing = LinearOutSlowInEasing), RepeatMode.Restart), label = "pulse")
            Box(Modifier.size(76.dp).scale(1f + 0.5f * t).alpha(0.5f * (1 - t)).background(Theme.teal, CircleShape))
        }
        Box(
            Modifier.size(76.dp).clip(CircleShape).background(if (speech.listening) Theme.teal else Theme.ink).clickable(enabled) {
                val ok = ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
                if (speech.listening || ok) speech.toggle() else ask.launch(Manifest.permission.RECORD_AUDIO)
            },
            Alignment.Center,
        ) {
            Icon(painterResource(if (speech.listening) R.drawable.ic_stop else R.drawable.ic_mic),
                if (speech.listening) "أوقف" else "ابدأ القراءة", tint = Theme.bg, modifier = Modifier.size(32.dp))
        }
    }
}

/** Two fingers make the text larger or smaller, and the words wrap again to fit. One finger still
 *  scrolls: only events with two pointers down are taken. */
private fun Modifier.pinchToSize(set: Settings) = pointerInput(Unit) {
    awaitEachGesture {
        awaitFirstDown(requireUnconsumed = false)
        var from = set.fontSize.toFloat()
        var scale = 1f
        var pinching = false
        do {
            val e = awaitPointerEvent()
            if (e.changes.count { it.pressed } >= 2) {
                if (!pinching) { pinching = true; from = set.fontSize.toFloat(); scale = 1f }
                scale *= e.calculateZoom()
                val size = (from * scale).roundToInt().coerceIn(Settings.FONT_RANGE)
                if (size != set.fontSize) set.fontSize = size
                e.changes.forEach { it.consume() }
            }
        } while (e.changes.any { it.pressed })
    }
}
