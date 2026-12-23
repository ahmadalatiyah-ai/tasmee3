package com.ahmad.tasmee3

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.Session
import com.ahmad.tasmee3.core.WState
import com.ahmad.tasmee3.core.arNum

/** «مراجعة»: how the reading went, the segments to look at again, and what to do next. */
@Composable
fun ResultScreen(model: AppModel) {
    val s = model.live.now
    val passed = s.words.take(s.pos).filter { !it.opt && !it.prior }
    val good = passed.count { it.state == WState.SHOWN && !it.revealed && it.id !in s.errAt }
    val again = s.weakSegs
    // Also the word the reading is held up at, when it was marked wrong: it can be heard too.
    val held = s.pos.takeIf { it < s.words.size && s.words[it].state == WState.BAD && model.voice.runs(listOf(it)).isNotEmpty() }
    val weak = s.weakIDs + listOfNotNull(held)
    val segs = weak.map { s.words[it].seg }.distinct()
    var offer by rememberSaveable { mutableStateOf(s.finished && model.offerSignIn()) }
    LaunchedEffect(offer) { if (offer) model.offered() }
    Column(Modifier.fillMaxSize().background(Theme.bg).readable().statusBarsPadding().navigationBarsPadding()) {
        ScreenTitle(if (s.finished) "النتيجة" else "مراجعة") { model.close() }
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 20.dp, vertical = 8.dp)) {
            item {
                Plain(if (!s.finished) s.title else worded(if (s.weakIDs.isEmpty()) "ما شاء الله، بلا أي خطأ" else "أحسنت، أكملت النص"),
                    fontFamily = Theme.amiri, fontSize = 26.sp, lineHeight = 38.sp, fontWeight = FontWeight.Bold)
                Text(listOfNotNull(s.accuracy?.let { "الدقة ${arNum(it)}٪" }, "وصلت ${arNum(s.pos)} من ${arNum(s.words.size)} كلمة").joinToString(" · "),
                    color = Theme.sub, fontSize = 14.sp)
                if (offer) Column(Modifier.padding(top = 14.dp).fillMaxWidth().background(Theme.card, RoundedCornerShape(14.dp)).padding(14.dp), Arrangement.spacedBy(8.dp)) {
                    Text("احفظ تقدّمك على كل أجهزتك", color = Theme.ink, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                    Text("سجّل الدخول ليبقى حفظك ونصوصك معك إن غيّرت الجهاز. والتطبيق يعمل بدونه كما هو.", color = Theme.sub, fontSize = 13.sp, lineHeight = 19.sp)
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        BigButton("سجّل الدخول", Look.FILLED) { model.show(Screen.ACCOUNT) }
                        BigButton("لاحقاً", Look.OUTLINE) { offer = false }
                    }
                }
                Row(Modifier.padding(vertical = 18.dp), Arrangement.spacedBy(8.dp)) {
                    Stat(good, "صحيحة", Theme.teal, Modifier.weight(1f))
                    Stat(s.missedCount, "لم تُسمع", Theme.orange, Modifier.weight(1f))
                    Stat(passed.count { it.revealed }, "مكشوفة", Theme.ink.copy(alpha = 0.7f), Modifier.weight(1f))
                    Stat(s.errs, "أخطاء", Theme.red, Modifier.weight(1f))
                }
                Text(when {
                    segs.isNotEmpty() -> "للمراجعة"
                    s.pos == 0 -> "ابدأ القراءة وستظهر هنا الكلمات التي تحتاج إلى مراجعة."
                    else -> "لا توجد كلمات تحتاج إلى مراجعة حتى الآن."
                }, color = Theme.sub, fontSize = 13.5.sp)
                if (model.voice.runs(weak).isNotEmpty())
                    Text("استمع إلى قراءتك، وإن كانت صحيحة فاضغط «قرأتها صحيحة» ليُحذف الخطأ.", color = Theme.sub, fontSize = 12.5.sp, lineHeight = 18.sp)
            }
            items(segs) { seg -> SegmentRow(s, seg, weak.filter { s.words[it].seg == seg }, model.voice, model.settings.quranFont, model::listen, model::forgive) }
        }
        HairLine()
        Column(Modifier.padding(horizontal = 20.dp, vertical = 12.dp), Arrangement.spacedBy(10.dp)) {
            if (again.isNotEmpty()) BigButton("راجع الأخطاء (${arNum(again.size)} ${if (again.size == 1) "مقطع" else "مقاطع"})", Look.FILLED, Modifier.fillMaxWidth()) {
                model.review(again)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                BigButton("أعد التسميع", Look.OUTLINE, Modifier.weight(1f)) { model.startOver(); model.close() }
                BigButton(if (model.hadith == null) "نص آخر" else "رواية أخرى", Look.OUTLINE, Modifier.weight(1f)) { model.leave() }
            }
        }
    }
}

@Composable
private fun Stat(n: Int, label: String, color: Color, modifier: Modifier) {
    Column(modifier.background(Theme.card, RoundedCornerShape(14.dp)).padding(vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(arNum(n), color = color, fontSize = 24.sp, fontWeight = FontWeight.Bold)
        Text(label, color = Theme.sub, fontSize = 12.sp)
    }
}

/** Words to look at that share a recording: hear it, and take the mark off. */
@Composable
private fun RunRow(s: Session, run: List<Int>, voice: Voice, onListen: (List<Int>) -> Unit, onForgive: (List<Int>) -> Unit) {
    val on = voice.playing == run.first()
    val text = run.joinToString(" ") { s.words[it].txt }
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Row(Modifier.weight(1f).clip(RoundedCornerShape(20.dp)).clickable(onClickLabel = if (on) "إيقاف" else "استمع إلى قراءتك") { onListen(run) },
            Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Box(Modifier.size(40.dp).background(if (on) Theme.teal else Theme.tealBg, CircleShape), Alignment.Center) {
                if (on) Box(Modifier.size(13.dp).background(Theme.bg, RoundedCornerShape(2.dp)))
                else Icon(Icons.Filled.PlayArrow, "استمع", tint = Theme.teal, modifier = Modifier.size(22.dp))
            }
            Plain(text, fontFamily = Theme.amiri, fontSize = 18.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Text("قرأتها صحيحة", Modifier.clip(RoundedCornerShape(20.dp)).border(1.dp, Theme.line, RoundedCornerShape(20.dp))
            .clickable { onForgive(run) }.padding(horizontal = 12.dp, vertical = 10.dp),
            color = Theme.tealSoft, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
    }
}

/** One segment, with the words to look at coloured. */
@Composable
fun SegmentRow(s: Session, seg: Int, weak: List<Int>, voice: Voice, quranFont: String, onListen: (List<Int>) -> Unit, onForgive: (List<Int>) -> Unit) {
    Column(Modifier.padding(top = 12.dp)) {
        Text("مقطع ${arNum(seg + 1)}", color = Theme.sub, fontSize = 12.sp)
        Text(buildAnnotatedString {
            for (w in s.words) if (w.seg == seg && !w.glue) {
                val c = when {
                    w.id in s.errAt -> Theme.red
                    w.state == WState.MISSED -> Theme.orange
                    w.revealed -> Theme.weakInk
                    w.opt -> Theme.optional
                    else -> Theme.ink.copy(alpha = 0.75f)
                }
                withStyle(SpanStyle(c)) { append(w.display(quranFont == "amiri") + " ") }
            }
        }, fontFamily = if (s.words.any { it.seg == seg && it.shown.isNotEmpty() }) Theme.quran(quranFont) else Theme.amiri, fontSize = 20.sp, lineHeight = 36.sp)
        for (run in voice.runs(weak)) RunRow(s, run, voice, onListen, onForgive)
        HairLine(Modifier.padding(top = 8.dp))
    }
}
