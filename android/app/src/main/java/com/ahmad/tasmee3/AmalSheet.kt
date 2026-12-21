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
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.layout.heightIn
import androidx.compose.ui.res.painterResource
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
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
import com.ahmad.tasmee3.core.Today
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import com.ahmad.tasmee3.core.arNum

/** The a'mal of a day and its night, with a tick for each one done. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AmalSheet(model: AppModel, onDismiss: () -> Unit) {
    val set = model.settings
    var shift by remember { mutableIntStateOf(0) }
    var picking by remember { mutableStateOf(false) }
    val a = Amal.day(model.amal, model.hijriOffset, shift)
    val month = Amal.months[a.day.m - 1]
    ModalBottomSheet(onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = Theme.sheet, contentColor = Theme.ink) {
        Column(Modifier.padding(horizontal = 20.dp).navigationBarsPadding()) {
            Text("الأعمال", fontSize = 22.sp, fontWeight = FontWeight.Bold)
            Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                RoundButton(Icons.AutoMirrored.Filled.KeyboardArrowLeft, "اليوم السابق") { shift -= 1 }
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Row(Modifier.clip(RoundedCornerShape(10.dp)).clickable(role = Role.Button, onClickLabel = "اختر شهراً ويوماً") { picking = !picking }
                        .padding(horizontal = 6.dp), Arrangement.spacedBy(5.dp), Alignment.CenterVertically) {
                        Text("${Today.days[java.time.LocalDate.now().plusDays(shift.toLong()).dayOfWeek.value % 7]} ${a.day.text} ${arNum(a.day.y)}", fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                        Icon(Icons.Filled.DateRange, null, tint = Theme.teal, modifier = Modifier.size(17.dp))
                    }
                    Text(if (shift == 0) "اليوم" else "العودة إلى اليوم", color = if (shift == 0) Theme.sub else Theme.teal,
                        fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold,
                        modifier = if (shift == 0) Modifier else Modifier.clickable(role = Role.Button) { shift = 0 })
                }
                RoundButton(Icons.AutoMirrored.Filled.KeyboardArrowRight, "اليوم التالي") { shift += 1 }
            }
            if (!picking) AmalProgress(a, set.amalDone)
            if (picking) AmalCalendar(model, a.day) { h -> shift = Amal.shift(h, model.hijriOffset); picking = false }
            else LazyColumn(Modifier.fillMaxWidth().pinchToSize({ set.fontSize }) { set.fontSize = it }, contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = 20.dp),
                verticalArrangement = Arrangement.spacedBy(20.dp)) {
                if (a.isEmpty) item { Text("لا أعمال خاصة لهذا اليوم", color = Theme.sub, modifier = Modifier.padding(top = 40.dp).fillMaxWidth()) }
                group("أعمال ليلة ${a.night.text}", a.nightItems, a.night.key + "|night", model, onDismiss)
                group("أعمال يوم ${a.day.text}", a.dayItems, a.day.key + "|day", model, onDismiss)
                group("أعمال السحر في $month", a.sahar, a.day.key + "|sahar", model, onDismiss)
                group("أعمال $month العامة", a.monthItems, a.day.key + "|month", model, onDismiss)
                item {
                    Text("التاريخ يتبع رؤية الهلال كما تُضبط في التطبيق، ويمكنك تعديله من الإعدادات.",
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

/** How much of what this day shows is ticked. */
@Composable
private fun AmalProgress(a: Amal.Day, doneList: String) {
    val keys = listOf(a.nightItems to a.night.key + "|night", a.dayItems to a.day.key + "|day", a.sahar to a.day.key + "|sahar", a.monthItems to a.day.key + "|month")
        .flatMap { (items, k) -> items.indices.map { "$k|$it" } }
    if (keys.isEmpty()) return
    val done = doneList.split("\n").toSet()
    val n = keys.count { it in done }
    Row(Modifier.fillMaxWidth().padding(bottom = 12.dp).clearAndSetSemantics { contentDescription = "أُنجز ${arNum(n)} من ${arNum(keys.size)}" },
        Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Bar(n.toFloat() / keys.size, Theme.raised, Modifier.weight(1f))
        Text("${arNum(n * 100 / keys.size)}٪", color = Theme.teal, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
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
                val y = Amal.hijri(java.time.LocalDate.now(), model.hijriOffset).y
                // Ticks of past years aren't kept.
                set.amalDone = s.filter { l -> l.startsWith("$y-") || l.startsWith("${y - 1}-") }.sorted().joinToString("\n")
            }, Alignment.Center) {
            if (done) Icon(Icons.Filled.Check, null, tint = Theme.bg, modifier = Modifier.size(18.dp))
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
            Plain(it.title, color = if (done) Theme.sub else Theme.ink, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
            if (body.isNotEmpty()) {
                // (Opened in full it is read, not glanced at: the reader's own size, in ink.)
                val open = long && expanded
                val size = if (open) set.fontSize else 17
                Plain(body, color = if (open) Theme.ink else Theme.soft, fontFamily = Theme.amiri, fontSize = size.sp, lineHeight = (size * if (open) 2f else 1.76f).sp,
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

/** Any day of the Hijri year, as in a calendar: the month, then the day. A dot marks a day
 *  (or the night before it) that has a'mal of its own. As AmalCalendar on iOS. */
@Composable
private fun AmalCalendar(model: AppModel, start: Amal.HDate, onPick: (Amal.HDate) -> Unit) {
    var y by remember { mutableIntStateOf(start.y) }
    var m by remember { mutableIntStateOf(start.m) }
    val today = Amal.hijri(java.time.LocalDate.now(), model.hijriOffset)
    // The first of the month under its day of the week (0 is Sunday).
    val lead = java.time.LocalDate.now().plusDays(Amal.shift(Amal.HDate(y, m, 1), model.hijriOffset).toLong()).dayOfWeek.value % 7
    // Months below zero, a gap at 0, the days of the week from 100, the empty places from 200, then the days.
    val cells = (1..12).map { -it } + listOf(0) + (100..106) + (200 until 200 + lead) + (1..Amal.length(y, m)).toList()
    Column(Modifier.fillMaxWidth().padding(bottom = 20.dp), Arrangement.spacedBy(14.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            RoundButton(Icons.AutoMirrored.Filled.KeyboardArrowLeft, "السنة السابقة") { y -= 1 }
            Text("${arNum(y)} هـ", fontSize = 18.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            RoundButton(Icons.AutoMirrored.Filled.KeyboardArrowRight, "السنة التالية") { y += 1 }
        }
        // 21 columns: three months or seven days across.
        LazyVerticalGrid(GridCells.Fixed(21), Modifier.fillMaxWidth().heightIn(max = 520.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            items(cells, span = { c -> androidx.compose.foundation.lazy.grid.GridItemSpan(if (c < 0) 7 else if (c == 0) 21 else 3) }) { c ->
                when {
                    c >= 200 -> Spacer(Modifier.height(1.dp))
                    c >= 100 -> Text(Today.days[c - 100], color = Theme.sub, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1,
                        softWrap = false, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                    c < 0 -> {
                        val k = -c; val on = k == m
                        Box(Modifier.heightIn(min = 40.dp).clip(RoundedCornerShape(11.dp)).background(if (on) Theme.teal else Theme.card)
                            .clickable(role = Role.Button) { m = k }, Alignment.Center) {
                            Text(Amal.months[k - 1], color = if (on) Theme.bg else Theme.ink, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }
                    c == 0 -> Spacer(Modifier.height(2.dp))
                    else -> {
                        val isToday = today == Amal.HDate(y, m, c)
                        val has = Amal.hasItems(model.amal, m, c)
                        Column(Modifier.heightIn(min = 48.dp).clip(RoundedCornerShape(10.dp)).background(if (isToday) Theme.teal else Theme.card)
                            .clickable(role = Role.Button) { onPick(Amal.HDate(y, m, c)) }, Arrangement.Center, Alignment.CenterHorizontally) {
                            Text(arNum(c), color = if (isToday) Theme.bg else Theme.ink, fontSize = 16.sp, fontWeight = if (isToday) FontWeight.Bold else FontWeight.Medium)
                            Box(Modifier.padding(top = 3.dp).size(5.dp).clip(CircleShape).background(if (has) (if (isToday) Theme.bg else Theme.gold) else androidx.compose.ui.graphics.Color.Transparent))
                        }
                    }
                }
            }
        }
        Text("النقطة: يوم أو ليلة لها أعمال خاصة", color = Theme.sub, fontSize = 12.sp)
        // How much of the month's own a'mal is ticked: the days gone by of this month, all of a past one.
        val now = y == today.y && m == today.m
        val keys = if (now || y < today.y || (y == today.y && m < today.m)) Amal.monthKeys(model.amal, y, m, if (now) today.d else Amal.length(y, m)) else emptyList()
        if (keys.isNotEmpty()) {
            val done = model.settings.amalDone.split("\n").toSet()
            val n = keys.count { it in done }
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Theme.card).padding(14.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(6.dp)) {
                Text(if (now) "التزامك في ${Amal.months[m - 1]} حتى اليوم" else "التزامك في ${Amal.months[m - 1]}", color = Theme.soft, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                    Bar(n.toFloat() / keys.size, Theme.raised, Modifier.weight(1f))
                    Text("${arNum(n * 100 / keys.size)}٪", color = Theme.teal, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
                Text("${arNum(n)} من ${arNum(keys.size)} من أعمال الأيام والليالي", color = Theme.sub, fontSize = 12.sp)
            }
        }
    }
}
