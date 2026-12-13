package com.ahmad.tasmee3

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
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
    Column(Modifier.fillMaxSize().background(Theme.bg).statusBarsPadding().navigationBarsPadding()) {
        ScreenTitle(if (s.finished) "النتيجة" else "مراجعة") { model.close() }
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 20.dp, vertical = 8.dp)) {
            item {
                Text(if (!s.finished) s.title else if (s.weakIDs.isEmpty()) "ما شاء الله، بلا أي خطأ" else "أحسنت، أكملت النص",
                    fontFamily = Theme.amiri, fontSize = 26.sp, lineHeight = 38.sp, fontWeight = FontWeight.Bold)
                Text(listOfNotNull(s.accuracy?.let { "الدقة ${arNum(it)}٪" }, "وصلت ${arNum(s.pos)} من ${arNum(s.words.size)} كلمة").joinToString(" · "),
                    color = Theme.sub, fontSize = 14.sp)
                Row(Modifier.padding(vertical = 18.dp), Arrangement.spacedBy(8.dp)) {
                    Stat(good, "صحيحة", Theme.teal, Modifier.weight(1f))
                    Stat(s.missedCount, "لم تُسمع", Theme.orange, Modifier.weight(1f))
                    Stat(passed.count { it.revealed }, "مكشوفة", Theme.ink.copy(alpha = 0.7f), Modifier.weight(1f))
                    Stat(s.errs, "أخطاء", Theme.red, Modifier.weight(1f))
                }
                Text(when {
                    again.isNotEmpty() -> "للمراجعة"
                    s.pos == 0 -> "ابدأ القراءة وستظهر هنا الكلمات التي تحتاج إلى مراجعة."
                    else -> "لا توجد كلمات تحتاج إلى مراجعة حتى الآن."
                }, color = Theme.sub, fontSize = 13.5.sp)
            }
            items(again) { SegmentRow(s, it) }
        }
        HairLine()
        Column(Modifier.padding(horizontal = 20.dp, vertical = 12.dp), Arrangement.spacedBy(10.dp)) {
            if (again.isNotEmpty()) BigButton("راجع الأخطاء (${arNum(again.size)} ${if (again.size == 1) "مقطع" else "مقاطع"})", Look.FILLED, Modifier.fillMaxWidth()) {
                model.review(again)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                BigButton("أعد التسميع", Look.OUTLINE, Modifier.weight(1f)) { model.startOver(); model.close() }
                BigButton("نص آخر", Look.OUTLINE, Modifier.weight(1f)) { model.leave() }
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

/** One segment, with the words to look at coloured. */
@Composable
private fun SegmentRow(s: Session, seg: Int) {
    Column(Modifier.padding(top = 12.dp)) {
        Text("مقطع ${arNum(seg + 1)}", color = Theme.sub, fontSize = 12.sp)
        Text(buildAnnotatedString {
            for (w in s.words) if (w.seg == seg) {
                val c = when {
                    w.id in s.errAt -> Theme.red
                    w.state == WState.MISSED -> Theme.orange
                    w.revealed -> Theme.weakInk
                    w.opt -> Theme.optional
                    else -> Theme.ink.copy(alpha = 0.75f)
                }
                withStyle(SpanStyle(c)) { append(w.txt + " ") }
            }
        }, fontFamily = Theme.amiri, fontSize = 20.sp, lineHeight = 36.sp)
        HairLine(Modifier.padding(top = 8.dp))
    }
}
