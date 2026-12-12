package com.ahmad.tasmee3

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.QuizResult
import com.ahmad.tasmee3.core.WState
import com.ahmad.tasmee3.core.Word
import com.ahmad.tasmee3.core.arNum

@Composable
fun QuizScreen(model: AppModel, q: QuizModel) {
    Column(Modifier.fillMaxSize().background(Theme.bg).statusBarsPadding().navigationBarsPadding()) {
        when (q.phase) {
            QuizModel.Phase.SETUP -> Setup(model, q)
            QuizModel.Phase.ASKING -> Asking(model, q)
            QuizModel.Phase.RESULT -> Result(model, q)
        }
    }
}

// region setup

@Composable
private fun Setup(model: AppModel, q: QuizModel) {
    var picking by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize()) {
        ScreenTitle("اختبرني") { model.close() }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp), Arrangement.spacedBy(20.dp)) {
            Column(Modifier.fillMaxWidth().background(Theme.tealCard, RoundedCornerShape(20.dp)).padding(18.dp), Arrangement.spacedBy(6.dp)) {
                Text("كيف يشتغل؟", color = Theme.tealSoft, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                Text("يطلع لك بداية مقطع من مكان عشوائي، وانت تكمّل الباقي من حفظك. كل كلمة تكشفها تنحسب غلط.",
                    color = Color(0xFFD6E8E2), fontSize = 14.5.sp, lineHeight = 25.sp)
            }
            Section("من وين أختبرك؟") {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    SourceRow(q, QuizModel.Source.ONE, "نص واحد", q.textLabel, q.text != null) {
                        Text("غيّر", color = Theme.tealSoft, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.clip(RoundedCornerShape(10.dp)).clickable(role = Role.Button) { picking = true }.padding(horizontal = 12.dp, vertical = 12.dp))
                    }
                    SourceRow(q, QuizModel.Source.DONE, "كل اللي خلصته",
                        if (q.done.isEmpty()) "ما خلصت ولا نص لين الحين" else "النصوص اللي عليها «تم» · ${arNum(q.done.size)}", q.done.isNotEmpty())
                    SourceRow(q, QuizModel.Source.WEAK, "مقاطعي الضعيفة",
                        if (q.weakCount == 0) "ما عندك مقاطع ضعيفة" else "اللي غلطت فيها قبل · ${arNum(q.weakCount)}", q.weakCount > 0)
                }
            }
            Section("عدد الأسئلة") {
                Segments(listOf(5, 10, 15, 20).map { it to arNum(it) }, model.settings.quizCount) { model.settings.quizCount = it; q.nothing = false }
            }
            Section("طول كل سؤال") {
                Segments(listOf(1 to "مقطع", 2 to "مقطعين", 3 to "٣ مقاطع"), model.settings.quizLength) { model.settings.quizLength = it; q.nothing = false }
            }
        }
        if (q.nothing) Text("المقاطع هنا قصيرة وما تكفي لسؤال. اختر نص أو نطاق أكبر.", color = Theme.orange, fontSize = 13.sp,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 6.dp))
        BottomButtons { BigButton("ابدأ الاختبار", Look.FILLED, Modifier.weight(1f), enabled = q.canBegin) { q.begin() } }
    }
    if (picking) {
        var query by remember { mutableStateOf("") }
        val shown = model.texts.filter { AR.stripDiacritics(query).trim() in AR.stripDiacritics(it.title) }
        PickList("اختر النص", shown.map { it.title }, shown.indexOfFirst { it.title == q.text?.title },
            search = { SearchField(query, "ابحث عن نص") { query = it } }, onPick = { q.pick(shown[it]) }, onDismiss = { picking = false })
    }
}

@Composable
private fun SourceRow(q: QuizModel, s: QuizModel.Source, title: String, sub: String, enabled: Boolean, trailing: @Composable () -> Unit = {}) {
    val on = q.source == s
    val shape = RoundedCornerShape(16.dp)
    Row(
        Modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.5f).clip(shape).background(if (on) Color(0xFF132A25) else Theme.card)
            .border(if (on) 1.5.dp else 1.dp, if (on) Theme.teal else Color(0xFF222D30), shape)
            .clickable(enabled, role = Role.RadioButton) { q.pick(s) }.semantics { selected = on }
            .heightIn(min = 64.dp).padding(start = 14.dp, end = 4.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(20.dp).border(if (on) 6.dp else 2.dp, if (on) Theme.teal else Color(0xFF3A4648), CircleShape))
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Text(sub, color = Theme.sub, fontSize = 12.5.sp, lineHeight = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (enabled) trailing()
    }
}

// endregion

// region questions

@Composable
private fun Asking(model: AppModel, q: QuizModel) {
    var leaving by remember { mutableStateOf(false) }
    BackHandler { leaving = true }
    val s = q.live.now
    val last = q.results.lastOrNull()
    ErrorBuzz(s.errs, model.settings.haptics)
    if (q.answered && last?.ok == true) SuccessBuzz(q.at, model.settings.haptics)

    Column(Modifier.fillMaxSize()) {
        Row(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            RoundButton(Icons.Filled.Close, "إنهاء الاختبار") { leaving = true }
            Text("سؤال ${arNum(q.at + 1)} من ${arNum(q.cards.size)}", Modifier.weight(1f), fontSize = 18.sp, fontWeight = FontWeight.Bold)
            Text("صح ${arNum(q.results.count { it.ok })}", color = Theme.tealSoft, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.background(Theme.tealBg, RoundedCornerShape(10.dp)).padding(horizontal = 10.dp, vertical = 5.dp))
        }
        Row(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(4.dp)) {
            for (i in q.cards.indices) Box(Modifier.weight(1f).height(6.dp).background(when {
                i < q.results.size -> if (q.results[i].ok) Theme.teal else Theme.orange
                i == q.at -> Theme.ink
                else -> Color(0xFF222D30)
            }, CircleShape))
        }
        CardArea(model, q, Modifier.weight(1f).padding(start = 16.dp, end = 16.dp, top = 14.dp))
        Text(if (s.heardNow.isEmpty() || q.answered) " " else "سُمع: ${s.heardNow}", color = Theme.tealSoft.copy(alpha = 0.8f), fontSize = 12.sp,
            maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp).height(20.dp))
        Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, bottom = 10.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
            Box(Modifier.width(108.dp)) { BigButton("اكشف كلمة", Look.OUTLINE, Modifier.fillMaxWidth(), enabled = !q.answered, size = 14f) { q.revealWord() } }
            Box(Modifier.alpha(if (q.answered) 0.35f else 1f)) { MicButton(model.speech, enabled = !q.answered) }
            Box(Modifier.width(108.dp)) {
                if (q.answered) BigButton(if (q.at + 1 < q.cards.size) "التالي" else "النتيجة", Look.FILLED, Modifier.fillMaxWidth()) { q.next() }
                else BigButton("تخطّي", Look.OUTLINE, Modifier.fillMaxWidth(), size = 14f) { q.next() }
            }
        }
    }
    if (leaving) AlertDialog(
        onDismissRequest = { leaving = false },
        containerColor = Color(0xFF1A2427), titleContentColor = Theme.ink,
        title = { Text("تنهي الاختبار؟", fontSize = 18.sp, fontWeight = FontWeight.Bold) },
        confirmButton = {
            if (q.results.isNotEmpty()) TextButton({ leaving = false; q.finish() }) { Text("شوف نتيجتي", color = Theme.teal) }
            TextButton({ leaving = false; model.close() }) { Text("اطلع", color = Theme.red) }
        },
        dismissButton = { TextButton({ leaving = false }) { Text("كمّل", color = Theme.soft) } },
    )
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun CardArea(model: AppModel, q: QuizModel, modifier: Modifier) {
    val s = q.live.now
    val c = q.cards[q.at]
    val shape = RoundedCornerShape(24.dp)
    Column(modifier.fillMaxWidth().background(Theme.card, shape).border(1.dp, Color(0xFF222D30), shape).padding(18.dp), Arrangement.spacedBy(10.dp)) {
        Text("${c.item.title} · مقطع ${arNum(c.segs.first + 1)}", color = Theme.sub, fontSize = 12.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        key(c.id, q.results.isEmpty()) {
            val view = remember { BringIntoViewRequester() }
            LaunchedEffect(s.cursor) { view.bringIntoView() }
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
                WordFlow(Modifier.fillMaxWidth()) {
                    for (w in s.words) {
                        val here = w.id == minOf(s.cursor, s.words.size - 1)
                        WordView(w, here && !q.answered, hint = false, peek = false, weak = false, model.settings.fontSize.toFloat(), model.settings.tashkeel,
                            if (here) Modifier.bringIntoViewRequester(view) else Modifier, tint = tint(w, w.id in s.errAt && q.answered))
                    }
                }
            }
        }
        val (text, color) = note(model, q)
        Text(text, color = color, fontSize = 13.5.sp, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
    }
}

private fun tint(w: Word, wrong: Boolean): Color? = when {
    w.prior -> Theme.tealSoft
    wrong -> Theme.red
    w.revealed -> Theme.weakInk
    else -> null
}

private fun note(model: AppModel, q: QuizModel): Pair<String, Color> {
    val r = q.results.lastOrNull()
    if (q.answered && r != null) return when {
        r.mistakes == 1 -> "غلط واحد في هذا السؤال" to Theme.red
        r.mistakes > 1 -> "الأغلاط في هذا السؤال: ${arNum(r.mistakes)}" to Theme.red
        r.missed > 0 -> "كلمات ما سمعتها زين: ${arNum(r.missed)} (بالبرتقالي)" to Theme.orange
        else -> "ممتاز، بدون ولا غلط" to Theme.teal
    }
    val s = q.live.now
    return when {
        s.words.getOrNull(s.pos)?.state == WState.BAD -> "غلط، أعد الكلمة أو اضغط «اكشف كلمة»" to Theme.red
        model.speech.listening -> "كمّل من حفظك…" to Theme.sub
        model.speech.status.isNotEmpty() -> model.speech.status to Theme.sub
        else -> "اضغط الميكروفون وكمّل من حفظك" to Theme.sub
    }
}

// endregion

// region result

@Composable
private fun Result(model: AppModel, q: QuizModel) {
    val good = q.results.size - q.wrong.size
    Column(Modifier.fillMaxSize()) {
        ScreenTitle("نتيجة الاختبار") { model.close() }
        Column(Modifier.fillMaxWidth().padding(vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text("${arNum(good)} من ${arNum(q.results.size)}", color = Theme.teal, fontSize = 46.sp, fontWeight = FontWeight.Bold)
            Text(if (q.wrong.isEmpty()) "ما شاء الله، بدون ولا غلط" else if (good * 10 >= q.results.size * 7) "أحسنت" else "يبيلها مراجعة",
                fontFamily = Theme.amiri, fontSize = 24.sp, lineHeight = 36.sp, fontWeight = FontWeight.Bold)
        }
        LazyColumn(Modifier.weight(1f).padding(horizontal = 16.dp)) { items(q.results) { ResultRow(it) } }
        BottomButtons {
            if (q.wrong.isNotEmpty()) BigButton("درّبني على الأخطاء", Look.FILLED, Modifier.weight(1.2f)) { q.practiseWrong() }
            BigButton("اختبار جديد", if (q.wrong.isEmpty()) Look.FILLED else Look.OUTLINE, Modifier.weight(1f)) { q.setup() }
        }
    }
}

@Composable
private fun ResultRow(r: QuizResult) {
    Row(Modifier.fillMaxWidth().heightIn(min = 62.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.size(28.dp).background(if (r.ok) Theme.tealBg else Color(0xFF3A1D1C), CircleShape), Alignment.Center) {
            Icon(if (r.ok) Icons.Filled.Check else Icons.Filled.Close, null, tint = if (r.ok) Theme.teal else Theme.red, modifier = Modifier.size(16.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(opening(r.card.item.lines[r.card.segs.first], 5) + " …", fontFamily = Theme.amiri, fontSize = 18.sp, lineHeight = 27.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("${r.card.item.title} · مقطع ${arNum(r.card.segs.first + 1)}", color = Theme.sub, fontSize = 12.sp, lineHeight = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Text(when {
            r.skipped -> "تخطّيته"
            r.mistakes > 0 -> "أغلاط: ${arNum(r.mistakes)}"
            r.missed > 0 -> "لم تُسمع: ${arNum(r.missed)}"
            else -> "صح"
        }, color = if (r.ok) Theme.teal else if (r.skipped || r.mistakes > 0) Theme.red else Theme.orange, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
    }
    HairLine()
}

// endregion
