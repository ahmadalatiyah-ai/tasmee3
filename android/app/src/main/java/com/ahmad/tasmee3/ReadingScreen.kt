package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.AR
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.TextStyle
import kotlinx.coroutines.launch
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.foundation.Image
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.material3.Surface
import androidx.compose.foundation.BorderStroke
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.foundation.layout.RowScope
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext
import com.ahmad.tasmee3.core.Session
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
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.unit.Constraints
import kotlin.math.roundToInt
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
    val chronic = remember(item.title, model.progress.weakVersion, set.highlightWeak) {
        if (set.highlightWeak) model.progress.chronic(item.title) else emptySet()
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

    // Changing the shape of the text: a picture of the old one covers it until the new one stands, then melts into it.
    val shot = rememberGraphicsLayer()
    var cover by remember { mutableStateOf<ImageBitmap?>(null) }
    val melt = remember { Animatable(1f) }
    val scope = rememberCoroutineScope()
    fun change(turn: () -> Unit) {
        scope.launch {
            melt.snapTo(1f)
            cover = runCatching { shot.toImageBitmap() }.getOrNull()
            turn()
            delay(300)
            melt.animateTo(0f, tween(220))
            cover = null
        }
    }
    var tools by remember { mutableStateOf(false) }
    var barHeight by remember { mutableIntStateOf(0) }
    // An open folding phone or a tablet: the list can be put away, and the mushaf shows two pages.
    val wide = LocalConfiguration.current.screenWidthDp >= 700
    val twoPages = wide && set.listHidden && !set.onePage && set.quranPages && model.hadith == null && item.marks != null && model.mushaf != null
    Box(Modifier.fillMaxSize().background(Theme.bg).then(if (twoPages) Modifier else Modifier.readable()).statusBarsPadding().navigationBarsPadding()) {
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.padding(horizontal = 16.dp, vertical = 6.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            RoundButton(Icons.AutoMirrored.Filled.ArrowBack, "رجوع") { model.leave() }
            TitleText(item.title, 18f, Modifier.weight(1f), FontWeight.Bold, ui = true)
            val paged = set.quranPages && model.hadith == null && item.marks != null && model.mushaf != null
            Row(Modifier.tourTarget(model, "view"), Arrangement.spacedBy(10.dp)) {
                if (wide) HeadButton(R.drawable.ic_sidebar, if (set.listHidden) "أظهر القائمة" else "أخف القائمة", !set.listHidden) { set.listHidden = !set.listHidden }
                if (wide && set.listHidden && paged) HeadButton(if (set.onePage) R.drawable.ic_two_pages else R.drawable.ic_one_page,
                    if (set.onePage) "اعرض صفحتين" else "اعرض صفحة واحدة", false) { change { set.onePage = !set.onePage } }
                if (model.hadith == null && item.marks != null && model.mushaf != null) Box(Modifier.size(44.dp).clip(CircleShape).background(Theme.raised)
                    .clickable(role = Role.Button) { change { set.quranPages = !set.quranPages } }, Alignment.Center) {
                    Icon(painterResource(R.drawable.ic_book_open), if (set.quranPages) "اعرض الآيات متتابعة" else "اعرض صفحات المصحف",
                        tint = if (set.quranPages) Theme.teal else Theme.soft, modifier = Modifier.size(20.dp))
                }
                if (model.hadith == null && !paged && !item.cat.isPoem()) RoundButton(if (set.joined) Icons.Filled.Menu else Icons.AutoMirrored.Filled.List,
                    if (set.joined) "اعرض كل مقطع وحده" else "اجعل الأسطر متصلة") { change { set.joined = !set.joined } }
            }
            Box(Modifier.tourTarget(model, "menu")) {
                RoundButton(Icons.Filled.MoreVert, "خيارات") { menu = true }
                DropdownMenu(menu, { menu = false }, shape = RoundedCornerShape(14.dp), containerColor = Theme.box) {
                    DropdownMenuItem({ Text("مراجعة القراءة", color = Theme.ink) }, { menu = false; model.show(Screen.RESULT) })
                    model.hadith?.let { h -> DropdownMenuItem({ Text("مشاركة الرواية", color = Theme.ink) }, { menu = false; ShareCard.share(context, h) }) }
                    if (model.hadith == null && !model.off("quiz")) DropdownMenuItem({ Text("اختبرني في هذا النص", color = Theme.ink) }, { menu = false; model.openQuiz(model.range) })
                    if (!model.off("reports")) DropdownMenuItem({ Text("اقتراح أو مشكلة", color = Theme.ink) }, { menu = false; suggesting = true })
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
        Box(Modifier.weight(1f)) {
            TextArea(model, item, weak, chronic, Modifier.fillMaxSize().drawWithContent { shot.record { this@drawWithContent.drawContent() }; drawLayer(shot) }, barHeight, twoPages) { reporting = it }
            cover?.let { Image(it, null, Modifier.fillMaxSize().background(Theme.bg.copy(alpha = melt.value)), alpha = melt.value) }
        }
    }
    // Everything the hand needs in one floating bar, so the text has the screen; it runs on under it.
    Surface(Modifier.align(Alignment.BottomCenter).padding(start = 12.dp, end = 12.dp, bottom = 4.dp)
        .then(if (wide) Modifier.widthIn(max = 560.dp).fillMaxWidth() else Modifier.fillMaxWidth())
        .onGloballyPositioned { barHeight = it.size.height },
        shape = RoundedCornerShape(30.dp), color = Theme.card.copy(alpha = 0.96f), shadowElevation = 8.dp, border = BorderStroke(1.dp, Theme.line)) {
        Column(Modifier.padding(vertical = 4.dp).animateContentSize(), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
            val listening = model.speech.listening
            // (While it listens, the call to press the mic has nothing to say.)
            val status = if (!listening && model.speech.status.isNotEmpty()) model.speech.status
                else if (listening && s.message == Session.START) "أستمع إليك…" else s.message
            // (What was heard takes the place of «أستمع إليك…», so the bar stays one line taller, not two.)
            if (status != Session.START && !(listening && s.message == Session.START && s.heardNow.isNotEmpty())) Text(status, color = Theme.sub, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(horizontal = 16.dp))
            if (s.heardNow.isNotEmpty()) Plain("سُمع: ${s.heardNow}", color = Theme.tealSoft.copy(alpha = 0.8f),
                fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 16.dp))
            // In sight once the mic stops, so it isn't missed in the menu.
            val review = !listening && s.pos > 0 && s.words.isNotEmpty()
            if (review && !wide) {
                Row(Modifier.padding(horizontal = 12.dp).fillMaxWidth().height(36.dp).clip(RoundedCornerShape(50)).background(Theme.tealBg)
                    .clickable(role = Role.Button) { model.show(Screen.RESULT) }, Arrangement.Center, Alignment.CenterVertically) {
                    Text("مراجعة القراءة", color = Theme.teal, fontSize = 14.5.sp, fontWeight = FontWeight.Bold)
                    if (s.errs > 0) Text("أخطاء ${arNum(s.errs)}", color = Theme.red, fontSize = 12.5.sp, fontWeight = FontWeight.Bold,
                        modifier = Modifier.padding(start = 8.dp).clip(RoundedCornerShape(50)).background(Theme.redBg).padding(horizontal = 7.dp, vertical = 2.dp))
                }
            }
            // The less used ones, behind «أدوات»; open until the tour has shown them.
            if ((tools || (!set.tourReadingDone && model.hadith == null))) Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 10.dp), Arrangement.spacedBy(6.dp)) {
                Box(Modifier.tourTarget(model, "chip.hint")) { Chip("تلميح", model.hint, 12) { model.hint = !model.hint } }
                Chip("دقيق", set.strict, 12) { model.toggleStrict() }
                Chip("اكشف الجملة", false, 12) { model.revealSentence() }
                if (model.hadith == null) Box(Modifier.tourTarget(model, "chip.range")) { Chip("النطاق", model.range != null, 12) { ranging = true } }
            }
            Row(Modifier.fillMaxWidth().padding(horizontal = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                SideButton("إعادة", rememberVectorPainter(Icons.Filled.Refresh), Modifier.tourTarget(model, "again")) { model.startOver() }
                SideButton(if (model.peek) "إخفاء الكل" else "إظهار الكل", painterResource(R.drawable.ic_eye), Modifier.tourTarget(model, "chip.peek"), on = model.peek) { model.peek = !model.peek }
                Box(Modifier.tourTarget(model, "mic")) { MicButton(model.speech, size = 48) }
                SideButton("اكشف الكلمة", painterResource(R.drawable.ic_eye), Modifier.tourTarget(model, "reveal")) { model.revealWord() }
                if (wide && review) SideButton(if (s.errs > 0) "المراجعة (${arNum(s.errs)})" else "المراجعة", painterResource(R.drawable.ic_one_page), on = true) { model.show(Screen.RESULT) }
                SideButton("أدوات", rememberVectorPainter(if (tools) Icons.Filled.KeyboardArrowDown else Icons.Filled.MoreVert), on = tools) { tools = !tools }
            }
        }
    }
    }
    if (ranging) RangeSheet(model, item) { ranging = false }
    var offering by remember { mutableStateOf<TextItem?>(null) }
    model.asking?.let { t ->
        Confirm("هل تود أن يُنشر هذا النص للجميع؟", "نعم، أرسله إليكم", "يصلنا النص لنراجعه، وقد نضيفه إلى التطبيق.", "لا، شكراً", Theme.teal,
            onYes = { offering = t }, onDismiss = { model.asking = null })
    }
    offering?.let { OfferTextSheet(model.outbox, it) { offering = null } }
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
private fun TextArea(model: AppModel, item: TextItem, weak: Set<Int>, chronic: Set<Int>, modifier: Modifier, under: Int, twoPages: Boolean, onReport: (Word) -> Unit) {
    // A far place is come to softly: the text fades, moves, and shows again.
    val fade = remember { Animatable(1f) }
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
    val poem = item.cat.isPoem() && model.hadith == null
    val joined = set.joined && model.hadith == null && !poem
    var width by remember { mutableIntStateOf(0) }
    // The Qur'an joined: cut into whole lines here, so that where one part of a long surah ends and the
    // next begins does not show.
    val measurer = rememberTextMeasurer(cacheSize = 0)
    val density = LocalDensity.current
    val lineFont = Theme.quran(set.quranFont)
    val lined: List<LineChunk>? = remember(segments, joined, width, set.fontSize, set.quranFont, set.tashkeel) {
        val room = width - with(density) { 36.dp.roundToPx() }
        if (!joined || item.marks == null || room <= 0) null else {
            val size = set.fontSize.toFloat()
            val style = TextStyle(fontFamily = lineFont, fontSize = with(density) { size.dp.toSp() })
            val pad = with(density) { 4.dp.roundToPx() }
            val gap = with(density) { 7.dp.roundToPx() }
            val ring = with(density) { (size * 1.18f).dp.roundToPx() }
            fun wide(i: Int) = if (i < 0) ring else s.words[i].display(set.quranFont == "amiri").let { if (set.tashkeel) it else AR.stripDiacritics(it) }
                .let { measurer.measure(it, style, softWrap = false, maxLines = 1).size.width } + pad
            val out = mutableListOf<LineChunk>()
            var run = mutableListOf<Int>()
            var last = -1
            /** What has gathered since the last break, cut into lines, a few lines to a part. */
            fun flush() {
                val lines = mutableListOf<MutableList<Int>>()
                var line = mutableListOf<Int>()
                var x = 0
                for (i in run) {
                    val w = wide(i)
                    if (line.isNotEmpty() && x + w > room) {
                        // An ayah's sign never starts a line: its last word goes down with it.
                        val down = if (i < 0 && line.size > 1) line.removeAt(line.lastIndex) else null
                        lines += line
                        line = mutableListOf()
                        x = 0
                        if (down != null) { line += down; x = wide(down) + gap }
                    }
                    line += i
                    x += w + gap
                }
                if (line.isNotEmpty()) lines += line
                val starts = lines.map { l -> l.first { it >= 0 } }
                for (k in lines.indices step 8) {
                    val to = minOf(k + 8, lines.size)
                    out += LineChunk((k until to).map { n -> starts[n]..(if (n + 1 < lines.size) starts[n + 1] - 1 else last) },
                        lines.subList(k, to).toList(), runsOn = k > 0, ends = to == lines.size)
                }
                run = mutableListOf()
            }
            for (r in segments) {
                val si = s.words.getOrNull(r.first)?.seg ?: -1
                val basmala = item.marks.getOrNull(si) == 0
                if (basmala || !item.notes?.getOrNull(si).isNullOrEmpty() || !item.heads?.getOrNull(si).isNullOrEmpty()) flush()
                if (basmala) { out += LineChunk(listOf(r), emptyList(), runsOn = false, ends = true); continue }
                for (i in r) if (!s.words[i].glue) run += i
                last = r.last
                item.marks.getOrNull(si)?.takeIf { it > 0 }?.let { run += -it }
            }
            flush()
            out
        }
    }
    val rows: List<List<IntRange>> = remember(segments, joined, lined) {
        if (lined != null) lined.map { it.ranges } else if (poem) segments.chunked(2) else if (!joined) segments.map { listOf(it) } else {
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
    // The Qur'an as the mushaf's pages and lines. A surah's name and basmala go on the page of the ayah after them.
    val mushaf = model.mushaf
    val paged = set.quranPages && model.hadith == null && item.marks != null && mushaf != null
    val surahs = remember { model.texts.filter { it.cat == QURAN && it.part == 0 }.map { it.title } }
    val pages: List<MushafPage> = remember(segments, paged) {
        if (!paged || mushaf == null) emptyList() else {
            val out = mutableListOf<MushafPage>()
            var waiting = mutableListOf<PageRow>()
            // Each line's surah: the one named at or before it. By line, not by what is loaded:
            // a range may leave out the line that carries the name.
            var named = surahs.indexOf(item.title) + 1
            val surahOf = item.lines.indices.map { i ->
                item.heads?.getOrNull(i).orEmpty().let { h -> if (h.isNotEmpty()) surahs.indexOf(h).let { if (it >= 0) named = it + 1 } }
                named
            }
            var line = -1
            for (r in segments) {
                val si = s.words.getOrNull(r.first)?.seg ?: -1
                val mark = item.marks?.getOrNull(si) ?: 0
                val head = item.heads?.getOrNull(si).orEmpty()
                val surah = surahOf.getOrNull(si) ?: named
                // (A surah read from its beginning opens with its name, as its page in the mushaf does.)
                if (head.isNotEmpty()) waiting += PageRow(head = head) else if (item.heads == null && si == 0) waiting += PageRow(head = item.title)
                if (mark == 0) { waiting += PageRow(basmala = r).also { it.first = r.first }; continue }
                val shown = r.filter { it < s.words.size && !s.words[it].glue }
                val glyphs = mushaf.glyphs(surah, mark, shown.size)
                val places = mushaf.places(surah, mark, shown.size) ?: List(shown.size) { maxOf(line, (out.lastOrNull()?.number ?: 1) * 16) }
                shown.forEachIndexed { k, id ->
                    val at = places[k]
                    if (out.isEmpty() || out.last().number != at / 16) { out += MushafPage(at / 16, id); line = -1 }
                    val p = out.last()
                    if (waiting.isNotEmpty()) { p.rows += waiting; waiting = mutableListOf(); line = -1 }
                    if (at != line) { p.rows += PageRow().also { it.first = id; it.page = at / 16 }; line = at }
                    p.rows.last().items += id
                    p.rows.last().codes += glyphs?.get(k) ?: ""
                    p.last = r.last
                }
                // (Its number has no room after the last word in places: it opens the next line.)
                if (places.lastOrNull() == line && mushaf.signIsNext(surah, mark)) {
                    line++
                    out.last().rows += PageRow().also { it.first = r.last; it.page = line / 16 }
                }
                out.lastOrNull()?.rows?.lastOrNull()?.let { it.items += -mark; it.codes += glyphs?.last() ?: "" }
            }
            out
        }
    }
    // The fonts of all the text's pages, not each as its page comes in sight: a page was seen to change its letters.
    val app = LocalContext.current.applicationContext
    LaunchedEffect(pages) { pages.forEach { MushafFonts.want(app, it.number) } }
    // The pages' rows one after another, each page closed by its number: a row at a time is
    // laid out as the reader scrolls, not a whole page of fifteen lines at once.
    val flat: List<PageRow> = remember(pages) { pages.flatMap { it.rows + PageRow(number = it.number) } }
    /** The row of the list that holds word [c]. */
    fun holder(c: Int) = if (paged) flat.indexOfLast { it.first in 0..c }.let { i -> if (i > 0 && flat[i - 1].head.isNotEmpty()) i - 1 else i }   // (with the surah's name over it)
        else rows.indexOfFirst { g -> g.any { c in it } }
    // Lines joined or apart, pages or not: the list is made anew, at the word that was at the top of the old one.
    val kept = remember { ListPlace() }
    val opened = remember(rows, pages) {
        val was = if (kept.segments === segments) kept.list?.firstVisibleItemIndex?.let(kept.top) ?: -1 else -1
        LazyListState(maxOf(0, holder(if (was >= 0) was else s.cursor))) to was
    }
    val list = opened.first
    /** The word that was at the top of the old list, and where it is in this one. */
    val wanted = opened.second
    val wantSpot = remember(list) { CursorSpot() }
    kept.list = list; kept.segments = segments
    // (Of a long joined row, the word as far into its words as the top of the screen is into the row.)
    kept.top = { i -> if (paged) flat.drop(i).firstOrNull { it.first >= 0 }?.first ?: -1 else rows.getOrNull(i)?.let { g ->
        val info = list.layoutInfo.visibleItemsInfo.firstOrNull { it.index == i }
        if (info == null || info.size <= 0) g.first().first
        else g.first().first + ((g.last().last - g.first().first).toLong() * (-info.offset).coerceIn(0, info.size) / info.size).toInt()
    } ?: -1 }
    val spot = remember { CursorSpot() }
    var top by remember { mutableStateOf(0f) }
    // The words change places unseen and come back in their new ones: moved in sight, the text was seen to shake.
    LaunchedEffect(list) {
        if (kept.shown) try {
            fade.snapTo(0f)
            delay(50)
            if (!paged && wantSpot.id >= 0) list.scrollBy(wantSpot.top - top - 20f)
        } finally { withContext(NonCancellable) { fade.animateTo(1f, tween(200)) } }
        kept.shown = true
    }
    var height by remember { mutableIntStateOf(0) }
    val cursor = s.cursor

    // Scroll only when the cursor has left the comfortable part of the screen, so the text
    // stays still while a page is being read.
    LaunchedEffect(cursor, height, rows, pages, twoPages) {
        // (Two pages turn by themselves; back from them, the list is taken to the cursor again.)
        if (paged && twoPages) { kept.followed = -1; return@LaunchedEffect }
        if (height == 0) return@LaunchedEffect
        // (Only a cursor that moved is followed: a change of layout leaves the reader where they were.)
        if (kept.followed == cursor) return@LaunchedEffect
        delay(60)
        kept.followed = cursor
        var far = false
        try {
            if (spot.id != cursor) {
                val seg = holder(cursor)
                if (seg < 0) return@LaunchedEffect
                if (list.layoutInfo.visibleItemsInfo.none { it.index == seg }) {
                    far = true
                    fade.animateTo(0f, tween(120))
                    list.scrollToItem(seg)
                }
                delay(60)
                if (spot.id != cursor) return@LaunchedEffect
            }
            // (Under the floating bar is not in sight.)
            if (spot.top - top >= 0 && spot.bottom - top <= (height - under) * 0.8f) return@LaunchedEffect
            val by = spot.top - top - height * 0.25f
            if (far) list.scrollBy(by) else list.animateScrollBy(by, tween(350))
        } finally {
            if (far) withContext(NonCancellable) { fade.animateTo(1f, tween(250)) }
        }
    }
    val below = with(LocalDensity.current) { under.toDp() } + 16.dp

    // A word as it is drawn. A word written together with it on screen is shown as one with it,
    // covered until both are read, and marked as the next word while either is.
    val word: @Composable (Int, Float, String?, FontFamily?) -> Unit = { i, size, glyph, glyphFont ->
        val now = model.live.now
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
                    Box(Modifier.pointerInput(i) { detectTapGestures(onLongPress = { if (!model.off("reports")) held = i }) }) {
                    if (held == i) DropdownMenu(true, { held = -1 }, shape = RoundedCornerShape(14.dp), containerColor = Theme.box) {
                        DropdownMenuItem({ Text("إبلاغ عن الكلمة", color = Theme.ink) }, { held = -1; onReport(w) })
                    }
                    WordView(w, atCursor, model.hint, model.peek, w.gid in weak, size, set.tashkeel,
                        (if (atCursor) Modifier.onGloballyPositioned {
                            spot.id = i; spot.top = it.positionInRoot().y; spot.bottom = spot.top + it.size.height
                        } else Modifier).then(if (wanted in i until j) Modifier.onGloballyPositioned { wantSpot.id = i; wantSpot.top = it.positionInRoot().y } else Modifier),
                        hold = w.seg == holdSeg && !w.prior && !w.revealed, quranFont = set.quranFont, chronic = w.gid in chronic,
                        glyph = glyph, glyphFont = glyphFont)
                    }
    }

    // A line of the mushaf (or a surah's name, its basmala, a page's number) in a page [widthDp] wide.
    val pageRow: @Composable (PageRow, Float) -> Unit = { row, widthDp ->
        val now = model.live.now
        // A size at which a line of the mushaf fits the width; a line still too wide is drawn smaller.
        val size = with(LocalDensity.current) { minOf(set.fontSize.toFloat(), (widthDp - 36) / 17.5f).coerceAtLeast(11f) }
        when {
            row.number > 0 -> Column(Modifier.fillMaxWidth().padding(bottom = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Plain(arNum(row.number), Modifier.padding(top = 8.dp, bottom = 4.dp).semantics { contentDescription = "الصفحة " + arNum(row.number) },
                    color = Theme.sub, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                Box(Modifier.fillMaxWidth().height(1.dp).background(Theme.line))
            }
            row.head.isNotEmpty() -> SurahHead(row.head, framed = true)
            row.basmala != null -> row.basmala.let { r ->
                Basmala(now.words.subList(r.first, minOf(r.last + 1, now.words.size)), cursor in r, size * 1.05f * 1.15f,
                    if (cursor in r) Modifier.onGloballyPositioned {
                        spot.id = cursor; spot.top = it.positionInRoot().y; spot.bottom = spot.top + it.size.height
                    } else Modifier)
            }
            else -> {
                val font = MushafFonts.ready[row.page]
                if (font != null && "" !in row.codes) {
                    // In the page's own font every full line is about as wide as every other (14 to 15 times
                    // the size): the size that makes that the width of the screen. A short line stays in the middle.
                    val g = with(LocalDensity.current) { (widthDp - 36) / maxOf(14.6f, remember(row) { MushafFonts.width(row.page, row.codes) }) }
                    PageLine(false, tight = true) {
                        row.items.forEachIndexed { k, it ->
                            if (it < 0) Box(Modifier.height((g * 1.6f).dp).semantics { contentDescription = "آية " + arNum(-it) }, Alignment.Center) {
                                Plain(row.codes[k], color = Theme.ink, fontFamily = font, fontSize = with(LocalDensity.current) { g.dp.toSp() },
                                    maxLines = 1, softWrap = false, modifier = Modifier.wrapContentHeight(unbounded = true))
                            } else word(it, g, row.codes[k], font)
                        }
                    }
                } else {
                    val context = LocalContext.current
                    LaunchedEffect(row.page) { MushafFonts.want(context, row.page) }
                    PageLine(row.items.size > 4) {
                        for (it in row.items) if (it < 0) AyahMark(-it, size) else word(it, size, null, null)
                    }
                }
            }
        }
    }
    if (paged && twoPages) {
        // Two pages side by side as the open book: the odd one on the right.
        val spreads = remember(pages) { pages.groupBy { (it.number - 1) / 2 }.values.toList() }
        fun spreadOf(c: Int): Int { val p = pages.lastOrNull { it.first <= c } ?: return 0; return maxOf(0, spreads.indexOfFirst { p in it }) }
        val pager = rememberPagerState(spreadOf(cursor)) { spreads.size }
        LaunchedEffect(cursor) { val to = spreadOf(cursor); if (to != pager.currentPage) pager.animateScrollToPage(to) }
        BoxWithConstraints(modifier.fillMaxSize().padding(bottom = with(LocalDensity.current) { under.toDp() })) {
            // As wide as half the screen, and no wider than lets fifteen lines stand in its height.
            val pageWidth = minOf(maxWidth.value / 2, maxHeight.value / 29 * 14.6f + 36)
            HorizontalPager(pager, Modifier.fillMaxSize(), verticalAlignment = Alignment.Top) { n ->
                Row(Modifier.fillMaxSize(), Arrangement.Center) {
                    // (A page whose neighbour isn't part of what is read stands alone, in the middle.)
                    val here = spreads.getOrNull(n).orEmpty().sortedByDescending { it.number % 2 }
                    for ((at, page) in here.withIndex()) {
                        Column(Modifier.width(pageWidth.dp).fillMaxHeight().verticalScroll(rememberScrollState()).padding(horizontal = 18.dp), Arrangement.spacedBy(2.dp)) {
                            page.rows.forEach { pageRow(it, pageWidth) }; pageRow(PageRow(number = page.number), pageWidth)
                        }
                        if (at < here.lastIndex) Box(Modifier.width(1.dp).fillMaxHeight().background(Theme.line))
                    }
                }
            }
        }
        return
    }
    // A poem keeps one shape from its first verse to its last: halves side by side only where
    // its widest verse fits so, else every verse's second half under its first.
    var poemWide by remember { mutableIntStateOf(0) }
    val poemSide = with(LocalDensity.current) { poemWide > 0 && poemWide + 36.dp.roundToPx() <= minOf(width - 36.dp.roundToPx(), 640.dp.roundToPx()) }
    LazyColumn(
        modifier.fillMaxWidth().onGloballyPositioned { top = it.positionInRoot().y; height = it.size.height; width = it.size.width }
            .pinchToSize({ set.fontSize }) { set.fontSize = it }.graphicsLayer { alpha = fade.value },
        state = list, contentPadding = PaddingValues(start = 18.dp, end = 18.dp, top = 8.dp, bottom = below), verticalArrangement = Arrangement.spacedBy(if (paged || lined != null) 2.dp else 14.dp),
    ) {
        if (paged) itemsIndexed(flat) { _, row -> pageRow(row, with(LocalDensity.current) { width.toDp().value })
        } else
        itemsIndexed(rows, key = { _, g -> g.first().first }) { n, group ->
            if (n == 0) model.hadith?.let { Plain(it.by, color = Theme.teal, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(bottom = 8.dp)) }
            val now = model.live.now
            val chunk = lined?.getOrNull(n)
            // (A part that runs on from the one before is as close to it as one line is to the next.)
            if (chunk != null && !chunk.runsOn && n > 0) Spacer(Modifier.height(12.dp))
            val first = if (chunk?.runsOn == true) -1 else now.words.getOrNull(group.first().first)?.seg ?: -1
            item.heads?.getOrNull(first)?.takeIf { it.isNotEmpty() }?.let { SurahHead(it) }
            item.notes?.getOrNull(first)?.takeIf { it.isNotEmpty() }?.let { LineNote(it) }
            // The basmala at the head of a surah (al-Fatiha's is its first ayah, numbered): one piece of calligraphy, still read.
            val basmala = group.size == 1 && item.marks?.getOrNull(first) == 0
            if (basmala) group.first().let { r ->
                Basmala(now.words.subList(r.first, minOf(r.last + 1, now.words.size)), cursor in r, set.fontSize.toFloat(),
                    if (cursor in r) Modifier.onGloballyPositioned {
                        spot.id = cursor; spot.top = it.positionInRoot().y; spot.bottom = spot.top + it.size.height
                    } else Modifier)
            } else if (poem) Verse(poemSide) {
                for (range in group) WordFlow(fit = poemSide, centered = !poemSide) {
                    for (i in range) if (i < now.words.size && !now.words[i].glue) word(i, set.fontSize.toFloat(), null, null)
                }
            } else if (chunk != null) Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                chunk.lines.forEachIndexed { k, line ->
                    WordFlow(Modifier.fillMaxWidth(), whole = !(chunk.ends && k == chunk.lines.lastIndex)) {
                        for (i in line) if (i < 0) AyahMark(-i, set.fontSize.toFloat())
                        else if (i < now.words.size) word(i, set.fontSize.toFloat(), null, null)
                    }
                }
            } else run {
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
                if (item.marks == null && model.hadith == null) SegMark(si + 1)
                for (i in range) if (i < now.words.size && !now.words[i].glue) word(i, set.fontSize.toFloat(), null, null)
                // The ayah's number, as in the mushaf: always shown, never read.
                if (mark > 0) AyahMark(mark, set.fontSize.toFloat())
              }
            }
            }
        }
        (model.hadith?.src ?: item.src)?.let { item("src") { Plain(it, color = Theme.sub, fontSize = 13.sp) } }
    }
    // Unseen and never placed: the poem's widest verses each on one line, measured to learn that width.
    // (Letters stand in for width when choosing which to try: the three longest are measured.)
    if (poem) {
        val widest = remember(rows) { rows.sortedByDescending { g -> g.sumOf { r -> r.sumOf { s.words.getOrNull(it)?.txt?.length ?: 0 } } }.take(3) }
        Layout({
            val now = model.live.now
            for (g in widest) Row {
                for (range in g) for (i in range) if (i < now.words.size && !now.words[i].glue) word(i, set.fontSize.toFloat(), null, null)
            }
        }) { ms, _ ->
            // (A verse's two halves: its words, a gap of 7dp after each but the halves' last.)
            val gap = 7.dp.roundToPx()
            poemWide = ms.mapIndexed { k, m -> m.measure(Constraints()).width + gap * maxOf(widest[k].sumOf { it.count() } - 2, 0) }.maxOrNull() ?: 0
            layout(0, 0) {}
        }
    }
}

/** A row of a page of the mushaf: a surah's name, its basmala, or a line (word ids, and an ayah's number as its negative where the ayah ends). */
private class PageRow(val head: String = "", val basmala: IntRange? = null, val number: Int = 0) {
    val items = mutableListOf<Int>()
    /** A line's page, and its items' glyphs in that page's font ("" where there is none). */
    var page = 0
    val codes = mutableListOf<String>()
    /** Its first word; -1 for a surah's name and for the row that closes a page with its number. */
    var first = -1
}
/** What the list was, for the next one to open at the same place. */
private class ListPlace { var list: LazyListState? = null; var segments: Any? = null; var top: (Int) -> Int = { -1 }; var followed = -1; var shown = false }
fun String.isPoem() = this == "الرثاء والشعر" || this == "الشعر الشعبي"

/**
 * A verse, in its poem's one shape: its halves facing each other at the two edges ([side]),
 * or both in the middle with the second under the first.
 */
@Composable
private fun Verse(side: Boolean, content: @Composable () -> Unit) {
    Layout(content, Modifier.fillMaxWidth()) { measurables, constraints ->
        val full = constraints.maxWidth
        val w = minOf(full, 640.dp.roundToPx())
        val x0 = (full - w) / 2
        val a = measurables[0].measure(Constraints(maxWidth = w))
        val b = measurables.getOrNull(1)?.measure(Constraints(maxWidth = w))
        val bh = b?.height ?: 0
        layout(full, if (side) maxOf(a.height, bh) else a.height + bh + 18.dp.roundToPx()) {
            // (Absolute places: the start edge is the right one. Stacked, each half fills the width and centres its own lines.)
            a.place(if (side) x0 + w - a.width else x0, 0)
            b?.place(x0, if (side) 0 else a.height)
        }
    }
}
private class MushafPage(val number: Int, val first: Int) { var last = first; val rows = mutableListOf<PageRow>() }

/**
 * A line of the mushaf: its words from edge to edge. The few words of a line cut short (where
 * the part read begins or ends) stay together in the middle; a line too wide is drawn smaller.
 */
@Composable
private fun PageLine(spread: Boolean, tight: Boolean = false, content: @Composable () -> Unit) {
    Layout(content, Modifier.fillMaxWidth()) { measurables, constraints ->
        val ps = measurables.map { it.measure(Constraints()) }
        val w = constraints.maxWidth
        val total = ps.sumOf { it.width }
        // (In the page's own font the words stand one against the next.)
        val least = if (tight) 0 else 3.dp.roundToPx() * (ps.size - 1)
        val k = if (total + least > w && total > 0) (w - least).toFloat() / total else 1f
        val gap = if (ps.size < 2) 0f else if (spread || k < 1f) (w - total * k) / (ps.size - 1) else if (tight) 0f else 7.dp.toPx()
        val h = ps.maxOfOrNull { it.height } ?: 0
        layout(w, h) {
            // From the right, as the line is read.
            var x = if (spread || k < 1f) w.toFloat() else (w + total + gap * (ps.size - 1)) / 2
            for (p in ps) {
                x -= p.width * k
                p.placeWithLayer(x.roundToInt(), ((h - p.height * k) / 2).roundToInt()) {
                    scaleX = k; scaleY = k; transformOrigin = TransformOrigin(0f, 0f)
                }
                x -= gap
            }
        }
    }
}

/** The basmala at the head of a surah as one piece of calligraphy (﷽ of Amiri), tinted by how its words were read. */
@Composable
private fun Basmala(words: List<Word>, at: Boolean, size: Float, modifier: Modifier) {
    val color = when {
        words.any { it.wrong || it.state == WState.BAD } -> Theme.red
        words.any { it.state == WState.MISSED } -> Theme.orange
        at -> Theme.teal
        else -> Theme.ink
    }
    Text("\uFDFD", modifier.fillMaxWidth().semantics { contentDescription = "بسم الله الرحمن الرحيم" }, color,
        with(LocalDensity.current) { (size * 0.9f).dp.toSp() }, fontFamily = Theme.basmala, textAlign = TextAlign.Center, maxLines = 1)
}

@Composable
private fun HeadButton(icon: Int, label: String, on: Boolean, onClick: () -> Unit) =
    Box(Modifier.size(44.dp).clip(CircleShape).background(Theme.raised).clickable(role = Role.Button, onClick = onClick), Alignment.Center) {
        Icon(painterResource(icon), label, tint = if (on) Theme.teal else Theme.soft, modifier = Modifier.size(20.dp))
    }

@Composable
private fun RowScope.SideButton(text: String, icon: Painter, modifier: Modifier = Modifier, on: Boolean = false, onClick: () -> Unit) {
    val color = if (on) Theme.teal else Theme.soft
    Column(modifier.weight(1f).clip(RoundedCornerShape(14.dp)).clickable(role = Role.Button, onClick = onClick).padding(vertical = 3.dp),
        Arrangement.spacedBy(1.dp), Alignment.CenterHorizontally) {
        Icon(icon, null, tint = color, modifier = Modifier.size(22.dp))
        Text(text, color = color, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, maxLines = if (LocalDensity.current.fontScale > 1.15f) 2 else 1, textAlign = TextAlign.Center, lineHeight = 14.sp)
    }
}

/** Starts and stops listening (asking for the microphone the first time); pulses while it listens. */
@Composable
fun MicButton(speech: SpeechEngine, enabled: Boolean = true, size: Int = 76) {
    val context = LocalContext.current
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) speech.start() else speech.permissionDenied()
    }
    Box(Modifier.size((size + 8).dp), Alignment.Center) {
        if (speech.listening) {
            val t by rememberInfiniteTransition(label = "pulse").animateFloat(0f, 1f,
                infiniteRepeatable(tween(1600, easing = LinearOutSlowInEasing), RepeatMode.Restart), label = "pulse")
            Box(Modifier.size(size.dp).scale(1f + 0.5f * t).alpha(0.5f * (1 - t)).background(Theme.teal, CircleShape))
        }
        Box(
            Modifier.size(size.dp).clip(CircleShape).background(if (speech.listening) Theme.teal else Theme.ink).clickable(enabled) {
                val ok = ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
                if (speech.listening || ok) speech.toggle() else ask.launch(Manifest.permission.RECORD_AUDIO)
            },
            Alignment.Center,
        ) {
            Icon(painterResource(if (speech.listening) R.drawable.ic_stop else R.drawable.ic_mic),
                if (speech.listening) "أوقف" else "ابدأ القراءة", tint = Theme.bg, modifier = Modifier.size((size * 0.42f).dp))
        }
    }
}

/** Two fingers make the text larger or smaller, and the words wrap again to fit. One finger still
 *  scrolls: only events with two pointers down are taken. */
internal fun Modifier.pinchToSize(get: () -> Int, put: (Int) -> Unit) = pointerInput(Unit) {
    awaitEachGesture {
        awaitFirstDown(requireUnconsumed = false)
        var from = get().toFloat()
        var scale = 1f
        var pinching = false
        do {
            val e = awaitPointerEvent()
            if (e.changes.count { it.pressed } >= 2) {
                if (!pinching) { pinching = true; from = get().toFloat(); scale = 1f }
                scale *= e.calculateZoom()
                val size = (from * scale).roundToInt().coerceIn(Settings.FONT_RANGE)
                if (size != get()) put(size)
                e.changes.forEach { it.consume() }
            }
        } while (e.changes.any { it.pressed })
    }
}

/** Some lines of the Qur'an joined: each line's words ([ranges]) and what stands on it (an ayah's number as its negative). */
private class LineChunk(val ranges: List<IntRange>, val lines: List<List<Int>>, val runsOn: Boolean, val ends: Boolean)
