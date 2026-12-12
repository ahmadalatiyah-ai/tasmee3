package com.ahmad.tasmee3

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.ui.res.painterResource
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.arNum

/** The list of texts, with search, categories and the last reading to go on with. */
@Composable
fun HomeScreen(model: AppModel) {
    val query = model.query
    val cat = model.cat
    val texts = model.texts
    val cats = remember(texts) {
        (listOf(ALL) + (if (model.userTexts.isEmpty()) emptyList() else listOf(MINE)) + texts.map { it.cat }).distinct()
    }
    val shown = remember(texts, query, cat) {
        val q = AR.stripDiacritics(query).trim()
        texts.filter { (cat == ALL || it.cat == cat || (cat == MINE && model.isMine(it))) && (q.isEmpty() || q in AR.stripDiacritics(it.title)) }
    }
    var deleting by remember { mutableStateOf<TextItem?>(null) }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Row(Modifier.padding(horizontal = 20.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Text("تسميع", Modifier.weight(1f), fontFamily = Theme.amiri, fontWeight = FontWeight.Bold, fontSize = 32.sp)
            RoundButton(Icons.Filled.Add, "أضف نصاً") { model.show(Screen.ADD) }
            RoundButton(Icons.Filled.Settings, "الإعدادات") { model.show(Screen.SETTINGS) }
        }
        SearchField(query, "ابحث عن دعاء أو زيارة", Modifier.padding(start = 20.dp, end = 20.dp, top = 8.dp)) { model.query = it }
        LazyColumn(Modifier.fillMaxSize(), model.homeList, contentPadding = PaddingValues(bottom = 60.dp)) {
            if (query.isEmpty()) item("continue") {
                Column { ContinueCard(model); if (texts.isNotEmpty()) TestRow { model.openQuiz() } }
            }
            item("cats") { Categories(cats, cat) { model.cat = it } }
            if (cat == MINE) item("mine") {
                Text("اضغط مطوّلاً على نص عشان تنقله لتصنيف ثاني أو تحذفه", color = Theme.sub, fontSize = 12.5.sp, modifier = Modifier.padding(horizontal = 20.dp))
            }
            items(shown, key = { it.title }) { TextRow(model, it, showCat = cat == ALL) { deleting = it } }
            if (shown.isEmpty() && texts.isNotEmpty()) item("none") {
                Box(Modifier.fillMaxWidth().padding(top = 40.dp), Alignment.Center) { Text("ما فيه نص بهالاسم", color = Theme.sub) }
            }
        }
    }
    deleting?.let { t ->
        Confirm("تحذف «${t.title}»؟", "حذف", "ما تقدر ترجعه بعد الحذف.", onYes = { model.delete(t) }, onDismiss = { deleting = null })
    }
}

@Composable
private fun TestRow(onClick: () -> Unit) {
    val shape = RoundedCornerShape(16.dp)
    Row(
        Modifier.padding(start = 20.dp, end = 20.dp, top = 12.dp).fillMaxWidth().clip(shape).border(1.dp, Theme.line, shape)
            .clickable(onClick = onClick).padding(horizontal = 16.dp).heightIn(min = 58.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.ic_test), null, tint = Color(0xFFE9C46A), modifier = Modifier.size(24.dp))
        Column(Modifier.weight(1f)) {
            Text("اختبرني", fontSize = 15.sp, fontWeight = FontWeight.Bold)
            Text("أسئلة عشوائية من اللي حفظته", color = Theme.sub, fontSize = 12.sp, lineHeight = 16.sp)
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = Theme.faint, modifier = Modifier.size(20.dp))
    }
}

@Composable
private fun ContinueCard(model: AppModel) {
    val title = model.progress.last ?: return
    val t = model.texts.firstOrNull { it.title == title } ?: return
    val p = model.progress.pos(title)
    if (p == 0 || model.progress.done(title)) return
    val total = maxOf(p, model.wordCounts[title] ?: p)
    Column(
        Modifier.padding(start = 20.dp, end = 20.dp, top = 16.dp).fillMaxWidth()
            .clip(RoundedCornerShape(20.dp)).background(Theme.tealCard).clickable { model.open(t) }.padding(18.dp),
        Arrangement.spacedBy(4.dp),
    ) {
        Text("أكمل من حيث وقفت", color = Theme.tealSoft, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        Text(t.title, fontFamily = Theme.amiri, fontWeight = FontWeight.Bold, fontSize = 24.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Bar(p.toFloat() / total, Color.White.copy(alpha = 0.12f), Modifier.weight(1f))
            Text("${arNum(p)} من ${arNum(total)}", color = Color(0xFFB8D9CF), fontSize = 12.5.sp)
        }
    }
}

/** Thin progress bar that fills from the right. */
@Composable
fun Bar(part: Float, ground: Color, modifier: Modifier = Modifier) {
    Box(modifier.height(5.dp).clip(CircleShape).background(ground)) {
        Box(Modifier.fillMaxHeight().fillMaxWidth(part.coerceIn(0f, 1f)).clip(CircleShape).background(Theme.teal))
    }
}

@Composable
private fun Categories(cats: List<String>, selected: String, onPick: (String) -> Unit) {
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 14.dp), Arrangement.spacedBy(8.dp)) {
        for (c in cats) Chip(c, on = c == selected) { onPick(c) }
    }
}

@Composable
fun Chip(text: String, on: Boolean, horizontal: Int = 15, onClick: () -> Unit) {
    Box(
        Modifier.height(38.dp).clip(CircleShape).background(if (on) Theme.ink else Theme.card)
            .border(1.dp, if (on) Color.Transparent else Theme.line, CircleShape)
            .clickable(role = Role.Button, onClick = onClick).semantics { this.selected = on }
            .padding(horizontal = horizontal.dp),
        Alignment.Center,
    ) { Text(text, color = if (on) Theme.bg else Theme.soft, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold, maxLines = 1) }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun TextRow(model: AppModel, t: TextItem, showCat: Boolean, onDelete: () -> Unit) {
    val mine = model.isMine(t)
    var menu by remember { mutableStateOf(false) }
    var moving by remember { mutableStateOf(false) }
    val total = model.wordCounts[t.title] ?: 0
    val p = model.progress.pos(t.title)
    Column(Modifier.combinedClickable(onLongClick = if (mine) ({ menu = true }) else null) { model.open(t) }.padding(horizontal = 20.dp)) {
        Row(Modifier.fillMaxWidth().heightIn(min = 66.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(t.title, fontFamily = Theme.amiri, fontSize = 21.sp, lineHeight = 30.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                val words = if (total > 0) "${arNum(total)} كلمة" else ""
                Text(if (showCat) listOf(t.cat, words).filter { it.isNotEmpty() }.joinToString(" · ") else words,
                    color = Theme.sub, fontSize = 12.5.sp, lineHeight = 16.sp)
            }
            if (model.progress.done(t.title)) {
                Text("تم ✓", color = Theme.teal, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
            } else if (p > 0 && total > 0) {
                Text("${arNum(maxOf(1, p * 100 / total))}٪", color = Theme.tealSoft, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = Theme.faint, modifier = Modifier.size(20.dp))
        }
        HairLine()
        DropdownMenu(menu, { menu = false }, shape = RoundedCornerShape(14.dp), containerColor = Color(0xFF1A2427)) {
            DropdownMenuItem({ Text("انقل لتصنيف ثاني", color = Theme.ink) }, { menu = false; moving = true })
            DropdownMenuItem({ Text("حذف", color = Theme.red) }, { menu = false; onDelete() })
        }
    }
    if (moving) {
        val cats = model.addCats
        PickList("انقل إلى", cats, cats.indexOf(t.cat), onPick = { model.move(t, cats[it]) }, onDismiss = { moving = false })
    }
}
