package com.ahmad.tasmee3

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.HadithAsk
import com.ahmad.tasmee3.core.HadithQuestion
import com.ahmad.tasmee3.core.QuizCard
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.QuizResult
import com.ahmad.tasmee3.core.WState
import com.ahmad.tasmee3.core.Word
import com.ahmad.tasmee3.core.arNum

@Composable
fun QuizScreen(model: AppModel, q: QuizModel) {
    Column(Modifier.fillMaxSize().background(Theme.bg).readable().statusBarsPadding().navigationBarsPadding()) {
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
        // What to be tested in, said and changed here: it opened on the tab it was pressed from, which nobody could guess.
        val parts = listOfNotNull("texts" to "النصوص", ("quran" to QURAN).takeIf { model.sections.any { it.name == QURAN } }, ("hadith" to "الروايات").takeIf { !model.off("hadith") })
        if (!q.fromText && parts.size > 1) Box(Modifier.padding(start = 12.dp, end = 12.dp, top = 2.dp, bottom = 8.dp)) {
            Segments(parts, if (q.hadith != null) "hadith" else if (q.quran) "quran" else "texts") { model.quizPart(it) }
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp), Arrangement.spacedBy(20.dp)) {
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(Theme.tealCard).ornament().padding(18.dp), Arrangement.spacedBy(6.dp)) {
                Text("كيف يعمل؟", color = Theme.onTealSoft, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                Text(if (q.hadith != null) "أسئلة عن الروايات التي حفظتها. الرواية التي تخطئ فيها تعود إليك أكثر من غيرها." else if (q.quran) "تظهر لك آية، وتكمل من حفظك الآية التي بعدها. اختبر نفسك في كل ما أتممته، أو اختر السور والأجزاء التي تريد." else "تظهر لك بداية مقطع من موضع عشوائي، وتكمل أنت الباقي من حفظك. كل كلمة تكشفها تُحسب خطأً.",
                    color = Theme.onTeal, fontSize = 14.5.sp, lineHeight = 25.sp)
            }
            if (q.hadith != null) HadithSetup(model, q) else if (q.quran) QuranSetup(model, q) else {
            Section("مصدر الأسئلة") {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    SourceRow(q, QuizModel.Source.ONE, "نص واحد", q.textLabel, q.text != null) {
                        Text("تغيير", color = Theme.tealSoft, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.clip(RoundedCornerShape(10.dp)).clickable(role = Role.Button) { picking = true }.padding(horizontal = 12.dp, vertical = 12.dp))
                    }
                    SourceRow(q, QuizModel.Source.DONE, "كل ما أتممته",
                        if (q.done.isEmpty()) "لم تُتمّ أي نص حتى الآن" else "النصوص التي عليها «تم» · ${arNum(q.done.size)}", q.done.isNotEmpty())
                    SourceRow(q, QuizModel.Source.WEAK, "مقاطعي الضعيفة",
                        if (q.weakCount == 0) "ليست لديك مقاطع ضعيفة" else "ما أخطأت فيه من قبل · ${arNum(q.weakCount)}", q.weakCount > 0)
                }
            }
            Section("عدد الأسئلة") {
                Segments(listOf(5, 10, 15, 20).map { it to arNum(it) }, model.settings.quizCount) { model.settings.quizCount = it; q.nothing = false }
            }
            Section("طول كل سؤال") {
                Segments(listOf(1 to "مقطع", 2 to "مقطعان", 3 to "٣ مقاطع"), model.settings.quizLength) { model.settings.quizLength = it; q.nothing = false }
            }
            }
        }
        if (q.nothing) Text(if (q.quran) "الآيات هنا لا تكفي لسؤال. اختر نطاقاً أكبر." else "المقاطع هنا قصيرة ولا تكفي لسؤال. اختر نصاً أو نطاقاً أكبر.", color = Theme.orange, fontSize = 13.sp,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 6.dp))
        BottomButtons { BigButton("ابدأ الاختبار", Look.FILLED, Modifier.weight(1f), enabled = q.canBegin) { q.begin() } }
    }
    if (picking) {
        var query by remember { mutableStateOf("") }
        val shown = q.texts.filter { AR.stripDiacritics(query).trim() in AR.stripDiacritics(it.title) }
        PickList("اختر النص", shown.map { it.title }, shown.indexOfFirst { it.title == q.text?.title },
            search = { SearchField(query, "ابحث عن نص") { query = it } }, onPick = { q.pick(shown[it]) }, onDismiss = { picking = false })
    }
}

@Composable
private fun HadithSetup(model: AppModel, q: QuizModel) {
    val known = q.known.size
    if (known == 0) Text("لم تحفظ أي رواية حتى الآن. سمّع رواية من حفظك أولاً، ثم اختبر نفسك فيها.", color = Theme.orange, fontSize = 14.5.sp, lineHeight = 25.sp)
    else Text("الروايات التي حفظتها: ${arNum(known)}", fontSize = 14.5.sp, fontWeight = FontWeight.SemiBold)
    Section("نوع الأسئلة") {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            for ((a, sub) in listOf(HadithAsk.REST to "تظهر بدايتها، وتكملها بصوتك", HadithAsk.WHOLE to "يظهر موضوعها وقائلها، وتقولها كاملة",
                HadithAsk.WHO to "تظهر الرواية، وتختار قائلها")) {
                val on = model.settings.quizAsks and a.bit != 0
                Choice(on, a.label, sub, many = true) { model.settings.quizAsks = model.settings.quizAsks xor a.bit }
            }
        }
    }
    Section("عدد الأسئلة") {
        Segments(listOf(5, 10, 15, 20).map { it to arNum(it) }, model.settings.quizCount) { model.settings.quizCount = it }
        if (known in 1 until model.settings.quizCount) Text("لكل رواية سؤال واحد، فسيكون عدد الأسئلة ${arNum(known)}.", color = Theme.sub, fontSize = 12.5.sp)
    }
}

/** The Qur'an: which part of it, how many questions, and how many ayat each. */
@Composable
private fun QuranSetup(model: AppModel, q: QuizModel) {
    var picking by remember { mutableStateOf(false) }
    val set = model.settings
    val chosen = q.chosen.count { t -> q.texts.any { it.title == t } }
    val done = q.done.size
    Section("نطاق الاختبار") {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (q.reading != null) PickRow(q.scope == QuizModel.Scope.NOW, "ما أقرؤه الآن", q.textLabel, true, { q.pick(QuizModel.Scope.NOW) })
            PickRow(q.scope == QuizModel.Scope.DONE, "كل ما أتممته",
                if (done == 0) "لم تُتمّ سورة أو جزءاً حتى الآن" else "السور والأجزاء التي عليها «تم» · ${arNum(done)}", done > 0, { q.pick(QuizModel.Scope.DONE) })
            PickRow(q.scope == QuizModel.Scope.CHOSEN, "سور وأجزاء أختارها", if (chosen == 0) "لم تختر شيئاً بعد" else "المختار: ${arNum(chosen)}", true,
                { if (chosen == 0) picking = true else q.pick(QuizModel.Scope.CHOSEN) }) {
                RowAction("اختيار", "اختيار السور والأجزاء") { picking = true }
            }
        }
    }
    Section("عدد الأسئلة") {
        Segments(listOf(5, 10, 15, 20).map { it to arNum(it) }, set.quizCount) { set.quizCount = it; q.nothing = false }
    }
    Section("طول كل سؤال") {
        Segments(listOf(1 to "آية", 2 to "آيتان", 3 to "٣ آيات"), set.quizLength) { set.quizLength = it; q.nothing = false }
    }
    if (picking) SurahPicker(q) { picking = false }
}

@Composable
private fun RowAction(text: String, label: String, onClick: () -> Unit) {
    Text(text, color = Theme.tealSoft, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold,
        modifier = Modifier.clip(RoundedCornerShape(10.dp)).clickable(onClickLabel = label, role = Role.Button, onClick = onClick).padding(horizontal = 12.dp, vertical = 12.dp))
}

/** Every juz' and every surah, to tick as many as wanted. */
@Composable
private fun SurahPicker(q: QuizModel, onDismiss: () -> Unit) {
    var query by remember { mutableStateOf("") }
    val shown = q.texts.filter { AR.stripDiacritics(query).trim() in AR.stripDiacritics(it.title) }
    val chosen = q.chosen
    val row: @Composable (TextItem) -> Unit = { t ->
        val on = t.title in chosen
        Row(Modifier.fillMaxWidth().clickable(role = Role.Checkbox) { q.toggle(t.title) }.semantics { selected = on }.heightIn(min = 50.dp),
            Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            TitleText(t.title, 19f, Modifier.weight(1f), color = if (on) Theme.teal else Theme.ink)
            Tick(on)
        }
        HairLine()
    }
    val head: @Composable (String) -> Unit = {
        Text(it, Modifier.padding(top = 14.dp, bottom = 2.dp).semantics { heading() }, color = Theme.teal, fontSize = 13.5.sp, fontWeight = FontWeight.Bold)
    }
    val (ajza, surahs) = shown.partition { it.part > 0 }
    androidx.compose.ui.window.Dialog(onDismiss) {
        Column(Modifier.fillMaxWidth().heightIn(max = 560.dp).background(Theme.sheet, RoundedCornerShape(24.dp)).padding(vertical = 16.dp)) {
            Row(Modifier.padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("اختر السور والأجزاء", Modifier.weight(1f), color = Theme.ink, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                if (chosen.isNotEmpty()) TextButton({ q.clearChosen() }) { Text("مسح الكل", color = Theme.red, fontSize = 14.sp, fontWeight = FontWeight.SemiBold) }
                TextButton(onDismiss) { Text("تم", color = Theme.teal, fontSize = 15.sp, fontWeight = FontWeight.Bold) }
            }
            Box(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) { SearchField(query, "ابحث عن سورة أو جزء") { query = it } }
            LazyColumn(Modifier.weight(1f, fill = false), contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 20.dp)) {
                if (ajza.isNotEmpty()) item { head("الأجزاء") }
                items(ajza, key = { it.title }) { row(it) }
                if (surahs.isNotEmpty()) item { head("السور") }
                items(surahs, key = { it.title }) { row(it) }
            }
        }
    }
}

@Composable
private fun SourceRow(q: QuizModel, s: QuizModel.Source, title: String, sub: String, enabled: Boolean, trailing: @Composable () -> Unit = {}) =
    PickRow(q.source == s, title, sub, enabled, { q.pick(s) }, trailing)

/** One choice of several, with a line about it and something to press at its end. */
@Composable
private fun PickRow(on: Boolean, title: String, sub: String, enabled: Boolean, onClick: () -> Unit, trailing: @Composable () -> Unit = {}) {
    val shape = RoundedCornerShape(16.dp)
    Row(
        Modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.5f).clip(shape).background(if (on) Theme.tealBg else Theme.card)
            .border(if (on) 1.5.dp else 1.dp, if (on) Theme.teal else Theme.line, shape)
            .clickable(enabled, role = Role.RadioButton, onClick = onClick).semantics { selected = on }
            .heightIn(min = 64.dp).padding(start = 14.dp, end = 4.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(20.dp).border(if (on) 6.dp else 2.dp, if (on) Theme.teal else Theme.faint, CircleShape))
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
    ErrorBuzz(s.errs, model.settings.haptics, model.settings.errorTone)
    if (q.answered && last?.ok == true) SuccessBuzz(q.at, model.settings.haptics)

    Column(Modifier.fillMaxSize()) {
        Row(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            RoundButton(Icons.Filled.Close, "إنهاء الاختبار") { leaving = true }
            Text("سؤال ${arNum(q.at + 1)} من ${arNum(q.cards.size)}", Modifier.weight(1f), fontSize = 18.sp, fontWeight = FontWeight.Bold)
            Text("صحيح: ${arNum(q.results.count { it.ok })}", color = Theme.tealSoft, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                modifier = Modifier.background(Theme.tealBg, RoundedCornerShape(10.dp)).padding(horizontal = 10.dp, vertical = 5.dp))
        }
        Row(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(4.dp)) {
            for (i in q.cards.indices) Box(Modifier.weight(1f).height(6.dp).background(when {
                i < q.results.size -> if (q.results[i].ok) Theme.teal else Theme.orange
                i == q.at -> Theme.ink
                else -> Theme.line
            }, CircleShape))
        }
        CardArea(model, q, Modifier.weight(1f).padding(start = 16.dp, end = 16.dp, top = 14.dp))
        Plain(if (s.heardNow.isEmpty() || q.answered) " " else "سُمع: ${s.heardNow}", color = Theme.tealSoft.copy(alpha = 0.8f), fontSize = 12.sp,
            maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp).height(20.dp))
        Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, bottom = 10.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
            Box(Modifier.width(108.dp)) { if (!q.asksWho) BigButton("اكشف كلمة", Look.OUTLINE, Modifier.fillMaxWidth(), enabled = !q.answered, size = 14f) { q.revealWord() } }
            if (!q.asksWho) Box(Modifier.alpha(if (q.answered) 0.35f else 1f)) { MicButton(model.speech, enabled = !q.answered) }
            Box(Modifier.width(108.dp)) {
                if (q.answered) BigButton(if (q.at + 1 < q.cards.size) "التالي" else "النتيجة", Look.FILLED, Modifier.fillMaxWidth()) { q.next() }
                else BigButton("تخطّي", Look.OUTLINE, Modifier.fillMaxWidth(), size = 14f) { q.next() }
            }
        }
    }
    if (leaving) AlertDialog(
        onDismissRequest = { leaving = false },
        containerColor = Theme.sheet, titleContentColor = Theme.ink,
        title = { Text("هل تريد إنهاء الاختبار؟", fontSize = 18.sp, fontWeight = FontWeight.Bold) },
        confirmButton = {
            if (q.results.isNotEmpty()) TextButton({ leaving = false; q.finish() }) { Text("عرض نتيجتي", color = Theme.teal) }
            TextButton({ leaving = false; model.close() }) { Text("إنهاء", color = Theme.red) }
        },
        dismissButton = { TextButton({ leaving = false }) { Text("متابعة", color = Theme.soft) } },
    )
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun CardArea(model: AppModel, q: QuizModel, modifier: Modifier) {
    val s = q.live.now
    val c = q.cards[q.at]
    val shape = RoundedCornerShape(24.dp)
    Column(modifier.fillMaxWidth().background(Theme.card, shape).border(1.dp, Theme.line, shape).padding(18.dp), Arrangement.spacedBy(10.dp)) {
        val h = c.hadith
        if (h == null) Text(c.label(), color = Theme.sub, fontSize = 12.5.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        else {
            Text(h.ask.label, color = Theme.sub, fontSize = 12.5.sp)
            if (h.ask != HadithAsk.WHO) {
                Plain(c.item.title, fontFamily = Theme.amiri, fontSize = 23.sp, lineHeight = 34.sp, fontWeight = FontWeight.Bold)
                Plain(h.by, color = Theme.teal, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        if (h != null && h.ask == HadithAsk.WHO) Who(model, q, h, Modifier.weight(1f)) else key(c.id, q.results.isEmpty()) {
            val view = remember { BringIntoViewRequester() }
            LaunchedEffect(s.cursor) { view.bringIntoView() }
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
                WordFlow(Modifier.fillMaxWidth()) {
                    s.words.forEachIndexed { k, w ->
                        val here = w.id == minOf(s.cursor, s.words.size - 1)
                        WordView(w, here && !q.answered, hint = false, peek = false, weak = false, model.settings.fontSize.toFloat(), model.settings.tashkeel,
                            if (here) Modifier.bringIntoViewRequester(view) else Modifier, tint = tint(w, w.id in s.errAt && q.answered))
                        // The Qur'an: each ayah ends with its number, as on the reading screen.
                        val mark = if (c.ayah != null && s.words.getOrNull(k + 1)?.seg != w.seg) c.item.marks?.getOrNull(w.seg) ?: 0 else 0
                        if (mark > 0) AyahMark(mark, model.settings.fontSize.toFloat())
                    }
                }
            }
        }
        val (text, color) = note(model, q)
        Text(text, color = color, fontSize = 13.5.sp, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
    }
}

@Composable
private fun Who(model: AppModel, q: QuizModel, h: HadithQuestion, modifier: Modifier) {
    Column(modifier.verticalScroll(remember(q.at) { ScrollState(0) }), Arrangement.spacedBy(10.dp)) {
        val size = model.settings.fontSize
        Plain(if (model.settings.tashkeel) h.text else AR.stripDiacritics(h.text), fontFamily = Theme.amiri, fontSize = size.sp, lineHeight = (size * 1.8f).sp)
        Spacer(Modifier.height(4.dp))
        for (n in h.names) {
            val right = q.answered && n == h.by
            val wrong = q.answered && n == q.picked && !right
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(if (right) Theme.tealBg else if (wrong) Theme.redBg else Theme.raised)
                    .clickable(!q.answered, role = Role.Button) { q.pick(n) }
                    .semantics { if (right) stateDescription = "الإجابة الصحيحة" else if (wrong) stateDescription = "إجابتك خطأ" }
                    .heightIn(min = 50.dp).padding(horizontal = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                val color = if (right) Theme.teal else if (wrong) Theme.red else Theme.ink
                Plain(n, Modifier.weight(1f), color = color, fontSize = 15.5.sp, fontWeight = FontWeight.SemiBold)
                if (right || wrong) Icon(if (right) Icons.Filled.Check else Icons.Filled.Close, null, tint = color, modifier = Modifier.size(18.dp))
            }
        }
    }
}

/** Where a question is from: the text and its segment, or the surah and the ayah asked for. */
private fun QuizCard.label(): String {
    val a = ayah ?: return "${item.title} · مقطع ${arNum(segs.first + 1)}"
    // A juz' holds several surahs: the one this ayah is in.
    val surah = item.heads?.take(a + 1)?.lastOrNull { it.isNotEmpty() } ?: item.title
    return "$surah · ${if (middle) "من وسط الآية" else "الآية"} ${arNum(item.marks?.getOrNull(a) ?: (a + 1))}"
}

private fun tint(w: Word, wrong: Boolean): Color? = when {
    w.prior -> Theme.tealSoft
    wrong -> Theme.red
    w.revealed -> Theme.weakInk
    else -> null
}

private fun note(model: AppModel, q: QuizModel): Pair<String, Color> {
    val r = q.results.lastOrNull()
    if (q.asksWho) return when {
        !q.answered -> "اختر اسم القائل" to Theme.sub
        r?.ok == true -> "إجابة صحيحة" to Theme.teal
        else -> "الإجابة الصحيحة باللون الأخضر" to Theme.red
    }
    if (q.answered && r != null) return when {
        r.mistakes == 1 -> "خطأ واحد في هذا السؤال" to Theme.red
        r.mistakes > 1 -> "الأخطاء في هذا السؤال: ${arNum(r.mistakes)}" to Theme.red
        r.missed > 0 -> "كلمات لم تُسمع جيداً: ${arNum(r.missed)} (بالبرتقالي)" to Theme.orange
        else -> "ممتاز، بلا أي خطأ" to Theme.teal
    }
    val s = q.live.now
    val whole = q.cards[q.at].hadith?.ask == HadithAsk.WHOLE
    return when {
        s.words.getOrNull(s.pos)?.state == WState.BAD -> "خطأ، أعد الكلمة أو اضغط «اكشف كلمة»" to Theme.red
        model.speech.listening -> (if (whole) "قلها من حفظك…" else "أكمل من حفظك…") to Theme.sub
        model.speech.status.isNotEmpty() -> model.speech.status to Theme.sub
        else -> (if (whole) "اضغط الميكروفون وقلها من حفظك" else "اضغط الميكروفون وأكمل من حفظك") to Theme.sub
    }
}

// endregion

// region result

@Composable
private fun Result(model: AppModel, q: QuizModel) {
    val good = q.results.size - q.wrong.size
    val review = q.hadith == HadithTest.REVIEW
    Column(Modifier.fillMaxSize()) {
        ScreenTitle(if (review) "نتيجة المراجعة" else "نتيجة الاختبار") { model.close() }
        Column(Modifier.fillMaxWidth().padding(vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text("${arNum(good)} من ${arNum(q.results.size)}", color = Theme.teal, fontSize = 46.sp, fontWeight = FontWeight.Bold)
            Text(if (q.wrong.isEmpty()) "ما شاء الله، بلا أي خطأ" else if (good * 10 >= q.results.size * 7) "أحسنت" else "تحتاج إلى مراجعة",
                fontFamily = Theme.amiri, fontSize = 24.sp, lineHeight = 36.sp, fontWeight = FontWeight.Bold)
        }
        var reviewing by remember { mutableStateOf<Int?>(null) }
        LazyColumn(Modifier.weight(1f).padding(horizontal = 16.dp)) {
            items(q.results.size) { i ->
                val has = q.reviews[i] != null
                Box(if (has) Modifier.clickable(onClickLabel = "راجع") { model.speech.stop(); reviewing = i } else Modifier) { ResultRow(q.results[i], has) }
            }
        }
        reviewing?.let { i -> q.reviews[i]?.let { (s, v) -> QuizReview(model, q, i, s, v) { v.stopPlaying(); reviewing = null } } }
        BottomButtons {
            if (q.wrong.isNotEmpty()) BigButton("درّبني على الأخطاء", Look.FILLED, Modifier.weight(1.2f)) { q.practiseWrong() }
            BigButton(if (review) "إنهاء المراجعة" else "اختبار جديد", if (q.wrong.isEmpty()) Look.FILLED else Look.OUTLINE, Modifier.weight(1f)) { if (review) model.close() else q.setup() }
        }
    }
}

@Composable
private fun ResultRow(r: QuizResult, review: Boolean = false) {
    Row(Modifier.fillMaxWidth().heightIn(min = 62.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.size(28.dp).background(if (r.ok) Theme.tealBg else Theme.redBg, CircleShape), Alignment.Center) {
            Icon(if (r.ok) Icons.Filled.Check else Icons.Filled.Close, null, tint = if (r.ok) Theme.teal else Theme.red, modifier = Modifier.size(16.dp))
        }
        Column(Modifier.weight(1f)) {
            Plain(opening(r.card.item.lines[r.card.ayah ?: r.card.segs.first], 5) + " …", fontFamily = Theme.amiri, fontSize = 18.sp, lineHeight = 27.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(r.card.hadith?.let { "${r.card.item.title} · ${it.ask.label}" } ?: r.card.label(), color = Theme.sub, fontSize = 12.sp, lineHeight = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (review) Text("راجع", color = Theme.teal, fontSize = 12.5.sp, fontWeight = FontWeight.Bold,
            modifier = Modifier.clip(RoundedCornerShape(50)).background(Theme.tealBg).padding(horizontal = 9.dp, vertical = 4.dp))
        Text(when {
            r.skipped -> "تم تخطّيه"
            r.mistakes > 0 -> "أخطاء: ${arNum(r.mistakes)}"
            r.missed > 0 -> "لم تُسمع: ${arNum(r.missed)}"
            else -> "صحيح"
        }, color = if (r.ok) Theme.teal else if (r.skipped || r.mistakes > 0) Theme.red else Theme.orange, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
    }
    HairLine()
}

// endregion

/** A wrong answer's words: hear your reading, and take a mark off if it was right. */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
private fun QuizReview(model: AppModel, q: QuizModel, i: Int, s: com.ahmad.tasmee3.core.Session, v: Voice, onDismiss: () -> Unit) {
    var tick by remember { androidx.compose.runtime.mutableIntStateOf(0) }
    androidx.compose.material3.ModalBottomSheet(onDismiss, containerColor = Theme.sheet, contentColor = Theme.ink) {
        key(tick) {
            val weak = s.weakIDs
            val segs = weak.map { s.words[it].seg }.distinct()
            LazyColumn(Modifier.padding(horizontal = 20.dp).navigationBarsPadding(), contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = 24.dp)) {
                item {
                    Plain(q.results[i].card.item.title, fontFamily = Theme.amiri, fontSize = 24.sp, lineHeight = 36.sp, fontWeight = FontWeight.Bold)
                    Text(if (v.runs(weak).isEmpty()) "لا تسجيل لهذه الكلمات." else "استمع إلى قراءتك، وإن كانت صحيحة فاضغط «قرأتها صحيحة» ليُحذف الخطأ.",
                        color = Theme.sub, fontSize = 12.5.sp, lineHeight = 18.sp)
                }
                items(segs.size) { k -> val seg = segs[k]; SegmentRow(s, seg, weak.filter { s.words[it].seg == seg }, v, model.settings.quranFont,
                    { run -> model.speech.stop(); v.toggle(run) }, { run -> q.forgive(i, run); tick++ }) }
            }
        }
    }
}
