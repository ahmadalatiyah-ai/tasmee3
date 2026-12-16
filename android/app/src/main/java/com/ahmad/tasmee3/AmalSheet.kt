package com.ahmad.tasmee3

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Check
import androidx.compose.ui.res.painterResource
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.border
import com.ahmad.tasmee3.core.Amal
import com.ahmad.tasmee3.core.AmalItem
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.arNum

/** The a'mal of a day and its night, with a tick for each one done. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AmalSheet(model: AppModel, onDismiss: () -> Unit) {
    val set = model.settings
    var shift by remember { mutableIntStateOf(0) }
    val a = Amal.day(model.amal, set.hijriOffset, shift)
    val month = Amal.months[a.day.m - 1]
    ModalBottomSheet(onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = Theme.sheet, contentColor = Theme.ink) {
        Column(Modifier.padding(horizontal = 20.dp).navigationBarsPadding()) {
            Text("الأعمال", fontSize = 22.sp, fontWeight = FontWeight.Bold)
            Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                RoundButton(Icons.AutoMirrored.Filled.KeyboardArrowLeft, "اليوم السابق") { shift -= 1 }
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("${a.day.text} ${arNum(a.day.y)}", fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                    Text(if (shift == 0) "اليوم" else "العودة إلى اليوم", color = if (shift == 0) Theme.sub else Theme.teal,
                        fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold,
                        modifier = if (shift == 0) Modifier else Modifier.clickable(role = Role.Button) { shift = 0 })
                }
                RoundButton(Icons.AutoMirrored.Filled.KeyboardArrowRight, "اليوم التالي") { shift += 1 }
            }
            LazyColumn(Modifier.fillMaxWidth(), contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = 20.dp),
                verticalArrangement = Arrangement.spacedBy(20.dp)) {
                if (a.isEmpty) item { Text("لا أعمال خاصة لهذا اليوم", color = Theme.sub, modifier = Modifier.padding(top = 40.dp).fillMaxWidth()) }
                group("أعمال ليلة ${a.night.text}", a.nightItems, a.night.key + "|night", model, onDismiss)
                group("أعمال يوم ${a.day.text}", a.dayItems, a.day.key + "|day", model, onDismiss)
                group("أعمال السحر في $month", a.sahar, a.day.key + "|sahar", model, onDismiss)
                group("أعمال $month العامة", a.monthItems, a.day.key + "|month", model, onDismiss)
                item {
                    Text("من «حقيبة المؤمن»، مقابَلةً بـ«مفاتيح الجنان». التاريخ بتقويم أم القرى، ويُعدَّل من الإعدادات إذا اختلفت رؤية الهلال عندكم.",
                        color = Theme.sub, fontSize = 12.sp)
                }
            }
        }
    }
}

private fun androidx.compose.foundation.lazy.LazyListScope.group(title: String, items: List<AmalItem>, key: String, model: AppModel, onDismiss: () -> Unit) {
    if (items.isEmpty()) return
    item {
        Column {
            Text(title, color = Theme.teal, fontSize = 15.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(bottom = 6.dp).semantics { heading() })
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(Theme.card)) {
                items.forEachIndexed { i, it ->
                    if (i > 0) Spacer(Modifier.fillMaxWidth().height(1.dp).background(Theme.line))
                    AmalRow(it, "$key|$i", model, onDismiss)
                }
            }
        }
    }
}

@Composable
private fun AmalRow(it: AmalItem, key: String, model: AppModel, onDismiss: () -> Unit) {
    val set = model.settings
    val done = set.amalDone.split("\n").contains(key)
    val text: TextItem? = it.open?.let { o -> model.texts.firstOrNull { t -> t.title == o } }
    val body = it.lines.joinToString("\n")
    val long = body.length > 160
    var expanded by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp)) {
        Box(Modifier.size(26.dp).clip(CircleShape).background(if (done) Theme.teal else Theme.card)
            .border(2.dp, if (done) Theme.teal else Theme.faint, CircleShape)
            .semantics { stateDescription = if (done) "تمّ" else "لم يتمّ" }
            .clickable(role = Role.Checkbox) {
                val s = set.amalDone.split("\n").filter { l -> l.isNotEmpty() }.toMutableSet()
                if (!s.remove(key)) s += key
                val y = Amal.hijri(java.time.LocalDate.now(), set.hijriOffset).y
                // Ticks of past years aren't kept.
                set.amalDone = s.filter { l -> l.startsWith("$y-") || l.startsWith("${y - 1}-") }.sorted().joinToString("\n")
            }, Alignment.Center) {
            if (done) Icon(Icons.Filled.Check, null, tint = Theme.bg, modifier = Modifier.size(18.dp))
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
            Text(it.title, color = if (done) Theme.sub else Theme.ink, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
            if (body.isNotEmpty()) {
                Text(body, color = Theme.soft, fontFamily = Theme.amiri, fontSize = 17.sp, lineHeight = 30.sp,
                    maxLines = if (long && !expanded) 3 else Int.MAX_VALUE, overflow = TextOverflow.Ellipsis)
                if (long) Text(if (expanded) "أقلّ" else "اقرأ الكل", color = Theme.teal, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clickable(role = Role.Button) { expanded = !expanded })
            }
            if (text != null) {
                Row(Modifier.clip(RoundedCornerShape(50)).background(Theme.tealBg).clickable(role = Role.Button) { onDismiss(); model.open(text) }
                    .padding(horizontal = 12.dp, vertical = 7.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_mic), null, tint = Theme.teal, modifier = Modifier.size(16.dp))
                    Text("سمّع «${text.title}»", color = Theme.teal, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
}
