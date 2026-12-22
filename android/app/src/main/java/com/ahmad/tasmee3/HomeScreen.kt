package com.ahmad.tasmee3

import androidx.compose.material3.TextButton
import androidx.compose.material3.AlertDialog
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.geometry.Offset
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.Spring
import androidx.compose.animation.animateContentSize
import androidx.compose.material3.Surface
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.width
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.ui.semantics.stateDescription
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.Sections
import com.ahmad.tasmee3.core.Today
import com.ahmad.tasmee3.core.Amal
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
    val sub = model.sub
    val sections = remember(texts) { model.sections }
    val mineOn = model.mineOn
    val cats = remember(sections, mineOn) {
        listOf(ALL, FAVS) + (if (mineOn) listOf(MINE) else emptyList()) + sections.map { it.name }.filter { it != QURAN }
    }
    // The panel took «نصوصي» away while it was open.
    if (!mineOn && cat == MINE) LaunchedEffect(Unit) { model.pick(ALL) }
    // The Qur'an has its own place in the bottom bar, not among the sections above the list.
    val inQuran = cat == QURAN
    val app = LocalContext.current
    var askMobile by remember { mutableStateOf(false) }
    LaunchedEffect(inQuran) { if (inQuran) askMobile = MushafFonts.enter(app) }
    if (askMobile) AlertDialog(
        onDismissRequest = { askMobile = false },
        containerColor = Theme.sheet, titleContentColor = Theme.ink, textContentColor = Theme.soft,
        title = { Text("تنزيل صفحات المصحف", fontSize = 18.sp, fontWeight = FontWeight.Bold) },
        text = { Text("أنت على بيانات الجوال، وحجم صفحات المصحف المطبوع نحو ٩٠ ميغابايت. تُنزَّل مرة واحدة، ويمكنك القراءة أثناء ذلك.") },
        confirmButton = { TextButton({ askMobile = false; MushafFonts.onMobile(app, true) }) { Text("نزّلها الآن", color = Theme.teal) } },
        dismissButton = { TextButton({ askMobile = false; MushafFonts.onMobile(app, false) }) { Text("على الواي فاي فقط", color = Theme.soft) } },
    )
    val section = sections.firstOrNull { it.name == cat }
    val favs = model.progress.favs
    val byJuz = model.quranByJuz
    val searching = query.isNotBlank()
    // What the list shows: a search looks through everything, whatever section is chosen.
    val shown: List<Sections.Row> = remember(texts, query, cat, sub, favs, byJuz) {
        val q = AR.stripDiacritics(query).trim()
        if (q.isNotEmpty()) return@remember texts.filter { (cat != QURAN || it.cat == QURAN) && q in AR.stripDiacritics(it.title) }.map { Sections.Row.Text(it) }
        // A juz' repeats surahs, so the ajza' have their own list under the Qur'an.
        val quran = cat == QURAN
        val list = texts.filter { if (it.part == 0) !(quran && byJuz) else quran && byJuz }
        val theirs = list.filter { !model.isMine(it) }
        when (cat) {
            FAVS -> favs.mapNotNull { f -> list.firstOrNull { it.title == f } }.map { Sections.Row.Text(it) }
            MINE -> list.filter { model.isMine(it) }.map { Sections.Row.Text(it) }
            ALL -> sections.filter { it.name != QURAN }.flatMap { s ->
                val r = Sections.rows(s, null, theirs)
                if (r.isEmpty()) emptyList() else listOf(Sections.Row.Head(s.name, false)) + r.map { if (it is Sections.Row.Head) it.copy(small = true) else it }
            }
            else -> section?.let { Sections.rows(it, sub, theirs) } ?: emptyList()
        }
    }
    val foldedList = model.settings.folded
    // Without the texts under a folded heading; a heading's key is its place in the list, or what folds it.
    val rows: List<Pair<Sections.Row, String?>> = remember(shown, foldedList) {
        val closed = foldedList.split("\n").toSet()
        var hide = false
        buildList {
            shown.forEachIndexed { i, r ->
                when {
                    r is Sections.Row.Head && r.group -> {
                        // A Ma'sum has du'as and ziyarat: each folds on its own.
                        val key = ((shown.getOrNull(i + 1) as? Sections.Row.Text)?.item?.cat ?: "") + "·" + r.text
                        hide = key in closed
                        add(r to key)
                    }
                    r is Sections.Row.Head -> { hide = false; add(r to null) }
                    !hide -> add(r to null)
                }
            }
        }
    }
    // The row the tour points at.
    val firstText = remember(rows) { rows.indexOfFirst { it.first is Sections.Row.Text } }
    val todayKind = if (searching || sub != null) null else if (cat == ALL) "all" else section?.today
    var deleting by remember { mutableStateOf<TextItem?>(null) }
    // The bar floats over the lists: small while a list is going down, whole again when it comes back up.
    var compact by remember { mutableStateOf(false) }
    val watch = remember {
        object : NestedScrollConnection {
            var run = 0f
            override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                if (available.y == 0f) return Offset.Zero
                if ((available.y < 0) != (run < 0)) run = 0f
                run += available.y
                if (run < -40f) compact = true else if (run > 40f) compact = false
                return Offset.Zero
            }
        }
    }
    LaunchedEffect(model.inHadith, cat) { compact = false }
    val noHadith = model.off("hadith")
    LaunchedEffect(noHadith) { if (noHadith) model.inHadith = false }
    Box(Modifier.fillMaxSize().statusBarsPadding().nestedScroll(watch)) {
        Column(Modifier.fillMaxSize().readable()) {
        Row(Modifier.padding(horizontal = 20.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Logo(38)
            Text(if (model.inHadith) "الروايات" else if (inQuran) QURAN else "تسميع", fontFamily = Theme.amiri, fontWeight = FontWeight.Bold, fontSize = 32.sp)
        }
        if (model.inHadith) HadithHome(model, Modifier.weight(1f)) else {
            SearchField(query, if (inQuran) "ابحث عن سورة أو جزء" else "ابحث عن دعاء أو زيارة", Modifier.padding(start = 20.dp, end = 20.dp, top = 8.dp)) { model.query = it }
            if (inQuran) QuranModes(byJuz) { model.byJuz(it) } else Box(Modifier.tourTarget(model, "chips")) { Categories(cats, cat) { model.pick(it) } }
            if (!searching && section != null && section.subs.size > 1) SubTabs(section, sub) { model.pickSub(it) }
            LazyColumn(Modifier.weight(1f).fillMaxWidth(), model.homeList, contentPadding = PaddingValues(bottom = 130.dp)) {
                val notice = model.notice
                if (model.outdated && query.isEmpty() && cat == ALL) item("update") { UpdateCard(model.config?.updateUrl) }
                if (notice != null && query.isEmpty() && cat == ALL) item("notice") { NoticeCard(notice.text) { model.closeNotice() } }
                if (query.isEmpty() && cat == ALL) model.occasionToday?.let { o -> item("occasion") { OccasionCard(o) } }
                if (todayKind != null) item("today") { TodayCard(model, todayKind) }
                if (query.isEmpty()) item("continue") {
                    ContinueCard(model)
                }
                if (cat == MINE && query.isEmpty()) item("mine") {
                    Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp), Arrangement.spacedBy(10.dp)) {
                        if (model.userTexts.isEmpty()) Text("لم تضف نصاً بعد. أضف دعاءً أو نصاً تحفظه وسمّعه كغيره.", color = Theme.sub, fontSize = 14.5.sp, lineHeight = 24.sp,
                            modifier = Modifier.padding(top = 18.dp))
                        BigButton("أضف نصاً", Look.FILLED, Modifier.fillMaxWidth()) { model.show(Screen.ADD) }
                        if (model.userTexts.isNotEmpty()) Text("اضغط مطوّلاً على نص لنقله إلى تصنيف آخر أو حذفه", color = Theme.sub, fontSize = 12.5.sp)
                    }
                }
                // A heading can repeat («العامة» under the du'as and the ziyarat).
                items(rows.size, key = { i -> rows[i].let { (r, k) -> if (r is Sections.Row.Text) r.item.title else k ?: "h$i" } }) { i ->
                    val fold = rows[i].second
                    when (val r = rows[i].first) {
                        is Sections.Row.Head -> if (fold != null) GroupHeading(r.text, closed = fold in foldedList.split("\n")) {
                            val s = foldedList.split("\n").filter { it.isNotEmpty() }.toMutableSet()
                            if (!s.remove(fold)) s += fold
                            model.settings.folded = s.sorted().joinToString("\n")
                        } else Heading(r.text, r.small)
                        is Sections.Row.Text -> TextRow(model, r.item, fav = r.item.title in favs, showCat = searching || cat == FAVS || cat == MINE,
                            short = !searching && cat != FAVS, tour = i == firstText) { deleting = r.item }
                    }
                }
                if (shown.isEmpty() && texts.isNotEmpty() && !(cat == MINE && query.isEmpty())) item("none") {
                    Box(Modifier.fillMaxWidth().padding(top = 40.dp), Alignment.Center) { Text(if (cat == FAVS && query.isEmpty()) "اضغط النجمة بجانب أي نص لتجده هنا" else "لا يوجد نص بهذا الاسم", color = Theme.sub) }
                }
            }
        }
        }
        BottomBar(model, compact, Modifier.align(Alignment.BottomCenter))
    }
    deleting?.let { t ->
        Confirm("هل تريد حذف «${t.title}»؟", "حذف", "لا يمكن استرجاعه بعد الحذف.", onYes = { model.delete(t) }, onDismiss = { deleting = null })
    }
}

/** Where the thumb reaches: the test, a new text, the settings. */
@Composable
private fun BottomBar(model: AppModel, compact: Boolean, modifier: Modifier) {
    val inQuran = model.cat == QURAN
    val quran = model.sections.any { it.name == QURAN }
    val count = 2 + listOf(quran, !model.off("hadith"), !model.off("quiz")).count { it }
    val at = if (model.inHadith) (if (quran) 2 else 1) else if (inQuran) 1 else 0
    val side by animateDpAsState(if (compact) 60.dp else 12.dp, spring(0.85f, Spring.StiffnessMediumLow), label = "bar")
    Surface(modifier.navigationBarsPadding().readable().padding(start = side, end = side, bottom = 10.dp).fillMaxWidth(),
        shape = CircleShape, color = Theme.card.copy(alpha = 0.96f), shadowElevation = 8.dp, border = BorderStroke(1.dp, Theme.line)) {
        BoxWithConstraints(Modifier.padding(5.dp).animateContentSize()) {
            val w = maxWidth / count
            // The mark of the tab that is open slides to it.
            val x by animateDpAsState(w * at, spring(0.8f, Spring.StiffnessMediumLow), label = "tab")
            Box(Modifier.matchParentSize()) { Box(Modifier.offset(x = x).width(w).fillMaxHeight().background(Theme.tealBg, CircleShape)) }
        Row {
            Tab("النصوص", R.drawable.ic_book, !model.inHadith && !inQuran, compact) {
                if (!model.inHadith || inQuran) { model.query = ""; model.pick(ALL) }
                model.inHadith = false
            }
            if (model.sections.any { it.name == QURAN }) Tab(QURAN, R.drawable.ic_quran, !model.inHadith && inQuran, compact, Modifier.tourTarget(model, "tab.quran")) {
                model.query = ""; model.pick(QURAN)
                model.inHadith = false
            }
            if (!model.off("hadith")) Tab("الروايات", R.drawable.ic_hadith, model.inHadith, compact, Modifier.tourTarget(model, "tab.hadith")) {
                if (model.inHadith) { model.hadithQuery = ""; model.pickHadith(ALL) }
                model.inHadith = true
            }
            if (!model.off("quiz")) Tab("اختبرني", R.drawable.ic_test, false, compact, Modifier.tourTarget(model, "tab.quiz")) {
                if (model.inHadith) model.openHadithQuiz(review = false) else if (model.texts.isNotEmpty()) model.openQuiz()
            }
            Tab("الإعدادات", R.drawable.ic_settings, false, compact, Modifier.tourTarget(model, "tab.settings")) { model.show(Screen.SETTINGS) }
        }
        }
    }
}

@Composable
private fun RowScope.Tab(text: String, icon: Int, on: Boolean, compact: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val color = if (on) Theme.teal else Theme.sub
    Column(
        modifier.weight(1f).clip(CircleShape).clickable(role = Role.Button, onClick = onClick).semantics { selected = on }.padding(vertical = if (compact) 10.dp else 6.dp),
        Arrangement.spacedBy(2.dp), Alignment.CenterHorizontally,
    ) {
        // (Small, the bar has icons only: the icon then says which tab it is.)
        Icon(painterResource(icon), if (compact) text else null, tint = color, modifier = Modifier.size(24.dp))
        if (!compact) Text(text, color = color, fontSize = 11.5.sp, lineHeight = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

@Composable
private fun ContinueCard(model: AppModel) {
    val title = model.progress.last ?: return
    val t = model.texts.firstOrNull { it.title == title } ?: return
    val p = model.progress.pos(title)
    // A surah to go on with shows under the Qur'an, and a du'a among the texts.
    if (p == 0 || model.progress.done(title) || (t.cat == QURAN) != (model.cat == QURAN)) return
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
fun Categories(cats: List<String>, selected: String, tail: @Composable () -> Unit = {}, onPick: (String) -> Unit) {
    val scroll = rememberScrollState()
    LaunchedEffect(selected) { if (selected == ALL) scroll.animateScrollTo(0) }
    Row(Modifier.horizontalScroll(scroll).padding(horizontal = 20.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp)) {
        for (c in cats) Chip(c, on = c == selected, icon = if (c == FAVS) painterResource(R.drawable.ic_star_on) else null) { onPick(c) }
        tail()
    }
}

@Composable
fun Chip(text: String, on: Boolean, horizontal: Int = 15, icon: Painter? = null, iconAfter: Boolean = false, onClick: () -> Unit) {
    Box(
        Modifier.height(38.dp).clip(CircleShape).background(if (on) Theme.ink else Theme.card)
            .border(1.dp, if (on) Color.Transparent else Theme.line, CircleShape)
            .clickable(role = Role.Button, onClick = onClick).semantics { this.selected = on }
            .padding(horizontal = horizontal.dp),
        Alignment.Center,
    ) {
        val color = if (on) Theme.bg else Theme.soft
        Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
            if (icon != null && !iconAfter) Icon(icon, null, tint = color, modifier = Modifier.size(16.dp))
            TitleText(worded(text), 13.5f, weight = FontWeight.SemiBold, ui = true, color = color)
            if (icon != null && iconAfter) Icon(icon, null, tint = color, modifier = Modifier.size(16.dp))
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun TextRow(model: AppModel, t: TextItem, fav: Boolean, showCat: Boolean, short: Boolean, tour: Boolean = false, onDelete: () -> Unit) {
    val mine = model.isMine(t)
    var menu by remember { mutableStateOf(false) }
    var moving by remember { mutableStateOf(false) }
    val total = model.wordCounts[t.title] ?: 0
    val p = model.progress.pos(t.title)
    Column(Modifier.tourTarget(model, if (tour) "row" else null).combinedClickable(onLongClick = if (mine) ({ menu = true }) else null) { model.open(t) }.padding(horizontal = 20.dp)) {
        Row(Modifier.fillMaxWidth().heightIn(min = 66.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                // Under its Ma'sum's heading a title doesn't repeat his name.
                val g = t.group
                TitleText(if (short && g != null && t.title.endsWith(" — $g")) t.title.dropLast(g.length + 3) else t.title, 21f)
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

/** The sub-sections of a section, smaller than the sections above them. */
@Composable
private fun SubTabs(section: Sections.Section, sub: String?, onPick: (String?) -> Unit) {
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(start = 20.dp, end = 20.dp, bottom = 8.dp), Arrangement.spacedBy(6.dp)) {
        for (n in listOf<String?>(null) + section.subs.map { it.name }) {
            val on = n == sub
            Box(Modifier.height(32.dp).clip(CircleShape).background(if (on) Theme.tealBg else Color.Transparent)
                .clickable(role = Role.Button) { onPick(n) }.semantics { selected = on }.padding(horizontal = 12.dp), Alignment.Center) {
                Text(n ?: "الكل", color = if (on) Theme.teal else Theme.sub, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

@Composable
private fun Heading(text: String, small: Boolean) {
    TitleText(worded(text), if (small) 15f else 17f, weight = FontWeight.Bold, ui = true, color = if (small) Theme.sub else Theme.teal,
        modifier = Modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, top = if (small) 16.dp else 22.dp, bottom = 4.dp).semantics { heading() })
}

/** A Ma'sum's name (or a shrine's city) over his du'as or ziyarat: in gold, larger than the titles under it, with a rule. */
@Composable
private fun GroupHeading(text: String, closed: Boolean, onFold: () -> Unit) {
    Column(Modifier.fillMaxWidth().padding(top = 14.dp)
        .clickable(role = Role.Button, onClickLabel = if (closed) "إظهار نصوصه" else "طيّ نصوصه", onClick = onFold)
        .padding(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 2.dp)
        .semantics { heading(); stateDescription = if (closed) "مطويّ" else "مفتوح" }) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            TitleText(text, 23f, weight = FontWeight.Bold, color = Theme.gold, modifier = Modifier.weight(1f))
            Icon(if (closed) Icons.AutoMirrored.Filled.KeyboardArrowRight else Icons.Filled.KeyboardArrowDown, null, tint = Theme.gold, modifier = Modifier.size(22.dp))
        }
        Box(Modifier.padding(top = 6.dp).fillMaxWidth().height(1.2.dp).background(Theme.gold.copy(alpha = 0.45f)))
    }
}

/** «اليوم الاثنين»: the du'a of the day and of tonight, and the ziyara of the day. */
@Composable
private fun TodayCard(model: AppModel, kind: String) {
    val amal = Amal.day(model.amal, model.hijriOffset)
    val items = Today.items(kind, model.texts, hide = model.config?.todayHide.orEmpty(), extra = model.config?.todayExtra.orEmpty(), hm = amal.day.m, hd = amal.day.d)
    val noAmal = model.off("amal")
    var showAmal by remember { mutableStateOf(false) }
    if (showAmal || model.amalAsked) AmalSheet(model) { showAmal = false; model.amalAsked = false }
    if (items.isEmpty() && (noAmal || amal.isEmpty)) return
    Column(Modifier.padding(start = 20.dp, end = 20.dp, top = 2.dp, bottom = 12.dp).fillMaxWidth().tourTarget(model, "today")
        .clip(RoundedCornerShape(18.dp)).background(Theme.card).border(1.dp, Theme.line, RoundedCornerShape(18.dp))
        .padding(horizontal = 16.dp, vertical = 12.dp)) {
        Text("اليوم " + Today.names().first, color = Theme.teal, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(bottom = 4.dp))
        for ((label, t) in items) {
            // Lit by the tour in place of the list's first row, when that is below the screen.
            Row(Modifier.fillMaxWidth().tourTarget(model, if (t == items.first().second) "row.alt" else null).clickable { model.open(t) }.padding(vertical = 8.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(label, color = Theme.sub, fontSize = 12.sp)
                    TitleText(t.title, 19f)
                }
                if (model.progress.done(t.title)) Text("تم ✓", color = Theme.teal, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
                else Text("‹", color = Theme.faint, fontSize = 20.sp)
            }
        }
        if (!noAmal && !amal.isEmpty) Row(Modifier.fillMaxWidth().clickable { showAmal = true }.padding(vertical = 8.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(amal.day.text, color = Theme.sub, fontSize = 12.sp)
                TitleText(worded(if (amal.count > 0) "أعمال اليوم والليلة" else "أعمال ${Amal.months[amal.day.m - 1]}"), 19f)
            }
            Text("‹", color = Theme.faint, fontSize = 20.sp)
        }
    }
}

/** Where a juz' begins: «من سورة البقرة ١٤٢»; the mark keeps the number apart from what follows. */
private fun juzStart(t: TextItem): String {
    val h = t.heads?.firstOrNull() ?: return ""
    val m = t.marks?.firstOrNull() ?: return ""
    return "من $h ${arNum(maxOf(m, 1))}\u200F"
}

/** السور or الأجزاء, under the Qur'an. */
@Composable
private fun QuranModes(byJuz: Boolean, onPick: (Boolean) -> Unit) {
    Row(Modifier.padding(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 10.dp).fillMaxWidth()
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

/** The control panel's message at the top of the home screen; it can be closed. */
@Composable
private fun UpdateCard(url: String?) {
    val context = androidx.compose.ui.platform.LocalContext.current
    Column(Modifier.padding(start = 20.dp, end = 20.dp, bottom = 12.dp).fillMaxWidth()
        .clip(RoundedCornerShape(16.dp)).background(Theme.tealBg).padding(14.dp), Arrangement.spacedBy(8.dp)) {
        Text("يتوفر إصدار أحدث من التطبيق. حدّثه لتصلك الإصلاحات والمزايا الجديدة.", color = Theme.ink, fontSize = 15.sp, lineHeight = 22.sp)
        if (url != null) androidx.compose.material3.TextButton({
            runCatching { context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(url))) }
        }) { Text("حدّث التطبيق", color = Theme.teal, fontSize = 15.sp, fontWeight = FontWeight.SemiBold) }
    }
}

@Composable
private fun NoticeCard(text: String, onClose: () -> Unit) {
    Row(Modifier.padding(start = 20.dp, end = 20.dp, bottom = 12.dp).fillMaxWidth()
        .clip(RoundedCornerShape(16.dp)).background(Theme.tealBg).padding(start = 14.dp, top = 12.dp, bottom = 12.dp, end = 4.dp),
        Arrangement.spacedBy(10.dp)) {
        Text(text, color = Theme.ink, fontSize = 15.sp, lineHeight = 22.sp, modifier = Modifier.weight(1f).padding(top = 4.dp))
        Box(Modifier.size(36.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "إغلاق الرسالة", onClick = onClose)
            .semantics { contentDescription = "إغلاق الرسالة" }, Alignment.Center) {
            Text("✕", color = Theme.sub, fontSize = 14.sp)
        }
    }
}
