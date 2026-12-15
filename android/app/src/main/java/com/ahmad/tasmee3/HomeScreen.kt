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
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.ui.res.painterResource
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.arNum

/** The list of texts, with search, categories and the last reading to go on with. */
@Composable
fun HomeScreen(model: AppModel) {
    // Progress that came from the account shows at once.
    model.progress.weakVersion
    val query = model.query
    val cat = model.cat
    val texts = model.texts
    val cats = remember(texts) {
        (listOf(ALL, FAVS) + (if (model.userTexts.isEmpty()) emptyList() else listOf(MINE)) + texts.map { it.cat }).distinct()
    }
    val favs = model.progress.favs
    val byJuz = model.quranByJuz
    val shown = remember(texts, query, cat, favs, byJuz) {
        val q = AR.stripDiacritics(query).trim()
        val list = if (cat == FAVS) favs.mapNotNull { f -> texts.firstOrNull { it.title == f } } else texts
        // A juz' repeats surahs, so the ajza' have their own list under the Qur'an.
        list.filter { (if (it.part == 0) !(cat == QURAN && byJuz) else if (cat == QURAN) byJuz else cat != ALL || q.isNotEmpty()) }
            .filter { (cat == ALL || cat == FAVS || it.cat == cat || (cat == MINE && model.isMine(it))) && (q.isEmpty() || q in AR.stripDiacritics(it.title)) }
    }
    var deleting by remember { mutableStateOf<TextItem?>(null) }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        Column(Modifier.weight(1f).readable()) {
        Row(Modifier.padding(horizontal = 20.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Logo(38)
            Text(if (model.inHadith) "الروايات" else "تسميع", fontFamily = Theme.amiri, fontWeight = FontWeight.Bold, fontSize = 32.sp)
        }
        if (model.inHadith) HadithHome(model, Modifier.weight(1f)) else {
            SearchField(query, "ابحث عن دعاء أو زيارة", Modifier.padding(start = 20.dp, end = 20.dp, top = 8.dp)) { model.query = it }
            Categories(cats, cat) { model.pick(it) }
            if (cat == QURAN) QuranModes(byJuz) { model.byJuz(it) }
            LazyColumn(Modifier.weight(1f).fillMaxWidth(), model.homeList, contentPadding = PaddingValues(bottom = 30.dp)) {
                if (query.isEmpty()) item("continue") {
                    ContinueCard(model)
                }
                if (cat == MINE) item("mine") {
                    Text("اضغط مطوّلاً على نص لنقله إلى تصنيف آخر أو حذفه", color = Theme.sub, fontSize = 12.5.sp, modifier = Modifier.padding(horizontal = 20.dp))
                }
                items(shown, key = { it.title }) { TextRow(model, it, fav = it.title in favs, showCat = cat == ALL || cat == FAVS) { deleting = it } }
                if (shown.isEmpty() && texts.isNotEmpty()) item("none") {
                    Box(Modifier.fillMaxWidth().padding(top = 40.dp), Alignment.Center) { Text(if (cat == FAVS && query.isEmpty()) "اضغط النجمة بجانب أي نص لتجده هنا" else "لا يوجد نص بهذا الاسم", color = Theme.sub) }
                }
            }
        }
        }
        BottomBar(model)
    }
    deleting?.let { t ->
        Confirm("هل تريد حذف «${t.title}»؟", "حذف", "لا يمكن استرجاعه بعد الحذف.", onYes = { model.delete(t) }, onDismiss = { deleting = null })
    }
}

/** Where the thumb reaches: the test, a new text, the settings. */
@Composable
private fun BottomBar(model: AppModel) {
    Column(Modifier.fillMaxWidth().background(Theme.card)) {
        HairLine()
        Row(Modifier.navigationBarsPadding().readable().padding(vertical = 6.dp)) {
            Tab("النصوص", R.drawable.ic_book, !model.inHadith) {
                if (!model.inHadith) { model.query = ""; model.pick(ALL) }
                model.inHadith = false
            }
            Tab("الروايات", R.drawable.ic_hadith, model.inHadith) {
                if (model.inHadith) { model.hadithQuery = ""; model.pickHadith(ALL) }
                model.inHadith = true
            }
            Tab("اختبرني", R.drawable.ic_test, false) {
                if (model.inHadith) model.openHadithQuiz(review = false) else if (model.texts.isNotEmpty()) model.openQuiz()
            }
            Tab("أضف نصاً", R.drawable.ic_add, false) { model.show(Screen.ADD) }
            Tab("الإعدادات", R.drawable.ic_settings, false) { model.show(Screen.SETTINGS) }
        }
    }
}

@Composable
private fun RowScope.Tab(text: String, icon: Int, on: Boolean, onClick: () -> Unit) {
    val color = if (on) Theme.teal else Theme.sub
    Column(
        Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).clickable(role = Role.Button, onClick = onClick).semantics { selected = on }.padding(vertical = 6.dp),
        Arrangement.spacedBy(2.dp), Alignment.CenterHorizontally,
    ) {
        Icon(painterResource(icon), null, tint = color, modifier = Modifier.size(24.dp))
        Text(text, color = color, fontSize = 11.5.sp, lineHeight = 16.sp, fontWeight = FontWeight.SemiBold)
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
        Modifier.padding(start = 20.dp, end = 20.dp, top = 2.dp, bottom = 12.dp).fillMaxWidth()
            .clip(RoundedCornerShape(22.dp)).background(Theme.tealCard).ornament().clickable { model.open(t) }.padding(18.dp),
        Arrangement.spacedBy(4.dp),
    ) {
        Text("أكمل من حيث توقّفت", color = Theme.onTealSoft, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        TitleText(t.title, 24f, weight = FontWeight.Bold, color = Theme.onTeal)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Bar(p.toFloat() / total, Color.White.copy(alpha = 0.12f), Modifier.weight(1f), Color(0xFF5FC2A6))
            Text("${arNum(p)} من ${arNum(total)}", color = Theme.onTealSoft, fontSize = 12.5.sp)
        }
    }
}

/** Thin progress bar that fills from the right. */
@Composable
fun Bar(part: Float, ground: Color, modifier: Modifier = Modifier, color: Color = Theme.teal) {
    Box(modifier.height(5.dp).clip(CircleShape).background(ground)) {
        Box(Modifier.fillMaxHeight().fillMaxWidth(part.coerceIn(0f, 1f)).clip(CircleShape).background(color))
    }
}

@Composable
fun Categories(cats: List<String>, selected: String, onPick: (String) -> Unit) {
    val scroll = rememberScrollState()
    LaunchedEffect(selected) { if (selected == ALL) scroll.animateScrollTo(0) }
    Row(Modifier.horizontalScroll(scroll).padding(horizontal = 20.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp)) {
        for (c in cats) Chip(c, on = c == selected, icon = if (c == FAVS) painterResource(R.drawable.ic_star_on) else null) { onPick(c) }
    }
}

@Composable
fun Chip(text: String, on: Boolean, horizontal: Int = 15, icon: Painter? = null, onClick: () -> Unit) {
    Box(
        Modifier.height(38.dp).clip(CircleShape).background(if (on) Theme.ink else Theme.card)
            .border(1.dp, if (on) Color.Transparent else Theme.line, CircleShape)
            .clickable(role = Role.Button, onClick = onClick).semantics { this.selected = on }
            .padding(horizontal = horizontal.dp),
        Alignment.Center,
    ) {
        val color = if (on) Theme.bg else Theme.soft
        Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
            if (icon != null) Icon(icon, null, tint = color, modifier = Modifier.size(16.dp))
            TitleText(text, 13.5f, weight = FontWeight.SemiBold, ui = true, color = color)
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun TextRow(model: AppModel, t: TextItem, fav: Boolean, showCat: Boolean, onDelete: () -> Unit) {
    val mine = model.isMine(t)
    var menu by remember { mutableStateOf(false) }
    var moving by remember { mutableStateOf(false) }
    val total = model.wordCounts[t.title] ?: 0
    val p = model.progress.pos(t.title)
    Column(Modifier.combinedClickable(onLongClick = if (mine) ({ menu = true }) else null) { model.open(t) }.padding(horizontal = 20.dp)) {
        Row(Modifier.fillMaxWidth().heightIn(min = 66.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                TitleText(t.title, 21f)
                val words = if (total > 0) "${arNum(total)} كلمة" else ""
                Text((if (t.part > 0) juzStart(t) + " · " else "") + if (showCat) listOf(t.cat, words).filter { it.isNotEmpty() }.joinToString(" · ") else words,
                    color = Theme.sub, fontSize = 12.5.sp, lineHeight = 16.sp)
            }
            if (model.progress.done(t.title)) {
                Text("تم ✓", color = Theme.teal, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
            } else if (p > 0 && total > 0) {
                Text("${arNum(maxOf(1, p * 100 / total))}٪", color = Theme.tealSoft, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
            }
            Box(
                Modifier.size(48.dp).offset(x = 12.dp).clip(CircleShape).clickable(role = Role.Button) { model.toggleFav(t) },
                Alignment.Center,
            ) {
                Icon(painterResource(if (fav) R.drawable.ic_star_on else R.drawable.ic_star),
                    if (fav) "أزل ${t.title} من المفضلة" else "أضف ${t.title} إلى المفضلة",
                    tint = if (fav) Theme.gold else Theme.faint, modifier = Modifier.size(22.dp))
            }
        }
        HairLine()
        DropdownMenu(menu, { menu = false }, shape = RoundedCornerShape(14.dp), containerColor = Theme.box) {
            DropdownMenuItem({ Text("انقل إلى تصنيف آخر", color = Theme.ink) }, { menu = false; moving = true })
            DropdownMenuItem({ Text("حذف", color = Theme.red) }, { menu = false; onDelete() })
        }
    }
    if (moving) {
        val cats = model.addCats
        PickList("انقل إلى", cats, cats.indexOf(t.cat), onPick = { model.move(t, cats[it]) }, onDismiss = { moving = false })
    }
}

private const val QURAN = "القرآن الكريم"

/** Where a juz' begins: «من سورة البقرة ١٤٢»; the mark keeps the number apart from what follows. */
private fun juzStart(t: TextItem): String {
    val h = t.heads?.firstOrNull() ?: return ""
    val m = t.marks?.firstOrNull() ?: return ""
    return "من $h ${arNum(maxOf(m, 1))}\u200F"
}

/** السور or الأجزاء, under the Qur'an. */
@Composable
private fun QuranModes(byJuz: Boolean, onPick: (Boolean) -> Unit) {
    Row(Modifier.padding(start = 20.dp, end = 20.dp, bottom = 10.dp).fillMaxWidth()
        .background(Theme.card, RoundedCornerShape(13.dp)).padding(3.dp)) {
        for (juz in listOf(false, true)) {
            val on = byJuz == juz
            Box(Modifier.weight(1f).heightIn(min = 34.dp).clip(RoundedCornerShape(10.dp))
                .background(if (on) Theme.teal else Color.Transparent)
                .semantics { selected = on }
                .clickable(role = Role.Tab) { onPick(juz) }, contentAlignment = Alignment.Center) {
                Text(if (juz) "الأجزاء" else "السور", color = if (on) Theme.bg else Theme.soft, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}
