package com.ahmad.tasmee3

import android.Manifest
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.arNum

/** One stop of the tour: the control it lights ([id], see [tourTarget]) and what it says about it. */
class TourStep(val id: String, val text: String)

/** The first-run tours; the same steps as ios/Tasmee3/Tour.swift. */
object Tour {
    val home = listOf(
        TourStep("chips", "هذه أقسام النصوص: الأدعية والزيارات والمناجاة وغيرها. و«المفضلة» تجمع ما علّمته بالنجمة."),
        TourStep("today", "بطاقة «اليوم»: دعاء اليوم وزيارته، وأعمال هذا اليوم من الشهر الهجري."),
        TourStep("row", "اضغط أي نص لتفتحه وتسمّعه من حفظك. وفي القائمة نجمة بجانب كل نص تضيفه إلى المفضلة، ومعها نسبة ما أتممته."),
        TourStep("tab.quran", "القرآن الكريم: سمّع السور أو الأجزاء."),
        TourStep("tab.hadith", "الروايات: احفظ روايات أهل البيت عليهم السلام وراجعها."),
        TourStep("tab.quiz", "اختبرني: أسئلة من مواضع متفرقة مما تحفظ. ومن أعلى صفحته تختار: النصوص أو القرآن الكريم أو الروايات."),
        TourStep("tab.settings", "الإعدادات: حجم الخط والمظهر والإشعارات. ومنها تعيد هذه الجولة متى شئت."),
    )
    val reading = listOf(
        TourStep("mic", "اضغط الميكروفون واقرأ من حفظك، فتظهر كل كلمة تنطقها صحيحة."),
        TourStep("chip.peek", "هذا الزر يعرض النص كاملاً لتقرأه أو تراجعه قبل التسميع، ثم يخفيه."),
        TourStep("chip.hint", "«تلميح» يُظهر أول حرف من الكلمة التالية إذا نسيتها."),
        TourStep("chip.range", "«النطاق» لتسميع مقاطع محددة فقط، أو للبدء من موضع تختاره."),
        TourStep("reveal", "«اكشف الكلمة» تُظهر الكلمة التالية إذا توقفت عندها."),
        TourStep("again", "«إعادة» ترجعك إلى الموضع الذي بدأت منه. وإذا ضغطتها مرة أخرى رجعت إلى أول النص."),
        TourStep("view", "من هنا تغيّر شكل العرض: كل مقطع وحده أو الأسطر متصلة، وفي القرآن الكريم صفحات المصحف المطبوع."),
        TourStep("word", "إذا وجدت خطأً في كلمة فاضغط عليها مطوّلاً، ثم اختر «إبلاغ عن الكلمة»."),
        TourStep("menu", "النقاط الثلاث: «مراجعة القراءة»، و«اختبرني في هذا النص»، وإرسال اقتراح أو مشكلة."),
    )
}

/** Marks a control a tour step lights; nothing once both tours are done. */
@Composable
fun Modifier.tourTarget(model: AppModel, id: String?): Modifier {
    if (id == null || (model.settings.tourHomeDone && model.settings.tourReadingDone)) return this
    // A row that scrolled away is no longer there to light.
    DisposableEffect(id) { onDispose { model.tourBounds.remove(id) } }
    return onGloballyPositioned { val r = it.boundsInRoot(); if (model.tourBounds[id] != r) model.tourBounds[id] = r }
}

/** The tour that is due on the screen shown, and after the first one the offer of the notices. */
@Composable
fun Tours(model: AppModel) {
    val set = model.settings
    var offer by remember { mutableStateOf(false) }
    when {
        offer -> NoticesOffer(model) { offer = false }
        model.screen == Screen.HOME && !model.inHadith && model.cat == ALL && !set.tourHomeDone ->
            TourOverlay(model, Tour.home) { set.tourHomeDone = true; offer = !set.notifyOn }
        model.screen == Screen.READING && model.current != null && model.hadith == null && !set.tourReadingDone ->
            TourOverlay(model, Tour.reading) { set.tourReadingDone = true }
    }
}

@Composable
private fun TourOverlay(model: AppModel, steps: List<TourStep>, onEnd: () -> Unit) {
    var i by remember(steps) { mutableIntStateOf(0) }
    val step = steps[i]
    BackHandler(onBack = onEnd)
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val d = LocalDensity.current
        val w = constraints.maxWidth.toFloat()
        val h = constraints.maxHeight.toFloat()
        val edge = with(d) { 8.dp.toPx() }
        // Lit only if it is on the screen (a row further down the list isn't).
        fun lit(id: String): Rect? = model.tourBounds[id]?.inflate(with(d) { 6.dp.toPx() })?.let { r ->
            val seen = r.intersect(Rect(edge, edge, w - edge, h - edge))
            seen.takeIf { it.width > 0 && it.height > r.height * 0.6f }
        }
        val hole = lit(step.id) ?: lit(step.id + ".alt")
        val below = hole != null && hole.center.y < h / 2
        val card = Theme.card
        // Drawn in the screen's own coordinates, as the bounds are: nothing here is mirrored for Arabic.
        Canvas(Modifier.fillMaxSize().pointerInput(Unit) { detectTapGestures { } }) {
            val round = CornerRadius(16.dp.toPx())
            drawPath(Path().apply {
                fillType = PathFillType.EvenOdd
                addRect(Rect(Offset.Zero, size))
                if (hole != null) addRoundRect(RoundRect(hole, round))
            }, Color.Black.copy(alpha = 0.66f))
            if (hole != null) {
                drawRoundRect(Color(0xFFE9C46A), hole.topLeft, hole.size, round, style = Stroke(2.dp.toPx()))
                // An arrow from the line to what it is about.
                val x = hole.center.x.coerceIn(48.dp.toPx(), size.width - 48.dp.toPx())
                val tip = if (below) hole.bottom + 3.dp.toPx() else hole.top - 3.dp.toPx()
                val base = if (below) hole.bottom + 15.dp.toPx() else hole.top - 15.dp.toPx()
                drawPath(Path().apply { moveTo(x, tip); lineTo(x - 11.dp.toPx(), base); lineTo(x + 11.dp.toPx(), base); close() }, card)
            }
        }
        // Under the lit control, or over it when it is low on the screen; in the middle when nothing is lit.
        Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
            if (hole != null && below) Spacer(Modifier.height(with(d) { hole.bottom.toDp() } + 14.dp)) else Spacer(Modifier.weight(1f))
            Column(Modifier.padding(horizontal = 20.dp).widthIn(max = 520.dp).fillMaxWidth().background(card, RoundedCornerShape(20.dp)).padding(18.dp), Arrangement.spacedBy(12.dp)) {
                Text("${arNum(i + 1)} من ${arNum(steps.size)}", color = Theme.sub, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
                Text(model.config?.tour?.get(step.id) ?: step.text, color = Theme.ink, fontSize = 16.sp, lineHeight = 25.sp)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Plain("تخطَّ الجولة", Theme.sub, onEnd)
                    Spacer(Modifier.weight(1f))
                    if (i > 0) Plain("السابق", Theme.teal) { i -= 1 }
                    Box(Modifier.heightIn(min = 48.dp).clip(CircleShape).background(Theme.ink).clickable(role = Role.Button) { if (i + 1 < steps.size) i += 1 else onEnd() }
                        .padding(horizontal = 22.dp), Alignment.Center) {
                        Text(if (i + 1 < steps.size) "التالي" else "تم", color = Theme.bg, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                    }
                }
            }
            if (hole != null && !below) Spacer(Modifier.height(with(d) { (h - hole.top).toDp() } + 14.dp)) else Spacer(Modifier.weight(1f))
        }
    }
}

@Composable
private fun Plain(text: String, color: Color, onClick: () -> Unit) {
    Box(Modifier.heightIn(min = 48.dp).clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 10.dp), Alignment.Center) {
        Text(text, color = color, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

/** Turns the notices on, asking the phone first where it must be asked (Android 13); [done] hears whether they are on. */
@Composable
fun rememberNoticesSwitch(model: AppModel, done: (Boolean) -> Unit): () -> Unit {
    val context = LocalContext.current
    val finish = { ok: Boolean ->
        val on = ok && Reminders.allowed(context)
        model.settings.notifyOn = on
        model.remind()
        done(on)
    }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { finish(it) }
    return { if (Build.VERSION.SDK_INT >= 33 && !Reminders.allowed(context)) ask.launch(Manifest.permission.POST_NOTIFICATIONS) else finish(true) }
}

const val NOTICES_REFUSED = "الإشعارات غير مسموحة لهذا التطبيق. يمكنك السماح بها من إعدادات الجهاز ثم تشغيلها من إعدادات التطبيق."

/** After the home tour: what the notices are, and the choice to have them, before the phone asks. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun NoticesOffer(model: AppModel, onDone: () -> Unit) {
    var refused by remember { mutableStateOf(false) }
    val turnOn = rememberNoticesSwitch(model) { if (it) onDone() else refused = true }
    ModalBottomSheet(onDone, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = Theme.sheet, contentColor = Theme.ink) {
        Column(Modifier.padding(start = 24.dp, end = 24.dp, bottom = 24.dp), Arrangement.spacedBy(16.dp)) {
            Icon(Icons.Filled.Notifications, null, tint = Theme.teal, modifier = Modifier.size(32.dp))
            Text("هل تريد أن يذكّرك التطبيق؟", fontSize = 21.sp, fontWeight = FontWeight.Bold)
            Text("يذكّرك بدعاء اليوم، وبمناسبات أهل البيت عليهم السلام، وبليالي الأعمال قبل حلولها. تختار ما تشاء منها وتوقفها متى شئت من الإعدادات.",
                color = Theme.soft, fontSize = 15.sp, lineHeight = 23.sp)
            if (refused) Text(NOTICES_REFUSED, color = Theme.orange, fontSize = 13.sp, lineHeight = 19.sp)
            BigButton("فعّل الإشعارات", Look.TEAL, Modifier.fillMaxWidth(), onClick = turnOn)
            Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button, onClick = onDone), Alignment.Center) {
                Text(if (refused) "إغلاق" else "ليس الآن", color = Theme.sub, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}
