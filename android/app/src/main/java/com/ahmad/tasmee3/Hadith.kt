package com.ahmad.tasmee3

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.ui.semantics.heading
import com.ahmad.tasmee3.core.Config
import com.ahmad.tasmee3.core.Doors
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.ui.platform.LocalContext
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DropdownMenu
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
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
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.arNum
import org.json.JSONObject

/**
 * Short narrations to learn by heart, from hadith.json (the iOS app's file): kept word for
 * word as in the books named in [src].
 */
class Hadith(val title: String, val cat: String, val by: String, val text: String, val src: String) {
    val item get() = TextItem("الروايات", title, listOf(text))
}

/** [top]: why to learn forty, shown above the list with its own source. */
class Hadiths(val top: Hadith, val all: List<Hadith>) {
    /** With the narrations the panel put under another door ([doors]: title → door). */
    fun moved(doors: Map<String, String>) = if (doors.isEmpty()) this else
        Hadiths(top, all.map { h -> doors[h.title]?.takeIf { it.isNotBlank() }?.let { Hadith(h.title, it, h.by, h.text, h.src) } ?: h })

    companion object {
        fun parse(json: String): Hadiths {
            fun one(o: JSONObject) = Hadith(o.optString("title"), o.optString("cat"), o.getString("by"), o.getString("text"), o.getString("src"))
            val o = JSONObject(json)
            val a = o.getJSONArray("items")
            return Hadiths(one(o.getJSONObject("top")), List(a.length()) { one(a.getJSONObject(it)) })
        }

        /** Those the app came with, and those added since from the control panel's archive. */
        fun load(context: Context): Hadiths {
            val mine = parse(context.assets.open("hadith.json").bufferedReader().use { it.readText() })
            val have = mine.all.map { it.title }.toSet()
            val added = runCatching { parse(JSONObject(added(context).readText()).put("top", JSONObject(TOP)).toString()).all }.getOrDefault(emptyList())
            return Hadiths(mine.top, mine.all + added.filter { it.title !in have })
        }

        private const val TOP = """{"by":"","text":"","src":""}"""
        private fun added(context: Context) = java.io.File(context.filesDir, "hadith-added.json")

        /**
         * Looks for narrations added from the panel (published/hadith: {v, items}) and keeps
         * them on the phone. True when they changed.
         */
        fun update(context: Context): Boolean = runCatching {
            val json = Cloud.text("published/hadith", "json") ?: return false
            val v = JSONObject(json).getInt("v")
            val file = added(context)
            if (file.exists() && runCatching { JSONObject(file.readText()).getInt("v") }.getOrNull() == v) return false
            parse(JSONObject(json).put("top", JSONObject(TOP)).toString())
            val next = java.io.File(file.path + ".new")
            next.writeText(json)
            next.renameTo(file)
        }.getOrDefault(false)
    }
}

private const val PLAN = "خطتي"
private const val LEARNT = "حفظتها"

/**
 * «الروايات»: why to learn them, the forty being learnt, what is due today, and the list.
 * Reciting one to its end without uncovering it makes it known.
 */
@Composable
fun HadithHome(model: AppModel, modifier: Modifier) {
    var planning by remember { mutableStateOf(false) }
    val plan = model.progress.hadith.plan
    // Progress that came from the account shows at once.
    model.progress.weakVersion
    val planned = plan?.titles.orEmpty().mapNotNull { t -> model.hadiths.all.firstOrNull { it.title == t } }
    val left = planned.filter { !model.progress.done(it.title) }
    if (plan == null && !model.settings.hadithSeen) Welcome(model, modifier) { planning = true }
    else HadithList(model, modifier, planned, left) { planning = true }
    // Changing the choice keeps the round; the next one begins when all of this is known.
    if (planning) PlanSheet(model, plan?.let { if (left.isEmpty()) it.round + 1 else it.round } ?: 1) { planning = false }
}

@Composable
private fun Welcome(model: AppModel, modifier: Modifier, onPlan: () -> Unit) {
    val top = model.hadiths.top
    Column(modifier.fillMaxWidth()) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 12.dp), Arrangement.spacedBy(16.dp)) {
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(Theme.tealCard).ornament().padding(22.dp), Arrangement.spacedBy(10.dp)) {
                Plain(top.by, color = Theme.onTealSoft, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                Plain(top.text, color = Theme.onTeal, fontFamily = Theme.amiri, fontSize = 29.sp, lineHeight = 54.sp)
                Plain(top.src, color = Theme.onTealSoft, fontSize = 13.sp)
            }
            Text("اختر أربعين رواية تحفظها واحدة بعد أخرى. ويذكّرك التطبيق بمراجعة ما حفظته كلما فتحت هذا القسم.",
                color = Theme.soft, fontSize = 15.sp, lineHeight = 27.sp)
        }
        // (Clear of the floating bar.)
        Column(Modifier.navigationBarsPadding().padding(bottom = 84.dp).padding(horizontal = 20.dp, vertical = 8.dp)) {
            BigButton("ابدأ حفظ أربعين حديثاً", Look.FILLED, Modifier.fillMaxWidth(), onClick = onPlan)
            TextButton({ model.settings.hadithSeen = true }, Modifier.fillMaxWidth()) {
                Text("تصفّح الروايات أولاً", color = Theme.soft, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

@Composable
private fun HadithList(model: AppModel, modifier: Modifier, planned: List<Hadith>, left: List<Hadith>, onPlan: () -> Unit) {
    val all = model.hadiths.all
    val known = model.known
    val plan = model.progress.hadith.plan
    val cat = model.hadithCat
    val query = AR.stripDiacritics(model.hadithQuery).trim()
    val cats = listOfNotNull(ALL, if (plan != null) PLAN else null, if (known.isNotEmpty() || cat == LEARNT) LEARNT else null)
    // The doors are many and will be more: one chip opens them all, and carries the name of the one chosen.
    val inDoor = cat !in cats
    var doors by remember { mutableStateOf(false) }
    // Every narration without its marks, made at the first letter searched for and not again at each one.
    val bare = remember(all) { lazy { all.associate { it.title to AR.stripDiacritics("${it.title} ${it.by} ${it.text} ${it.src}") } } }
    val shown = remember(all, planned, known, cat, query) {
        when (cat) { ALL -> all; PLAN -> planned; LEARNT -> known; else -> all.filter { it.cat == cat } }
            .filter { query.isEmpty() || query in bare.value[it.title].orEmpty() }
    }
    if (doors) DoorsSheet(model, all, cat) { doors = false }
    UnderBars(modifier, {
        SearchField(model.hadithQuery, "ابحث في الروايات") { model.hadithQuery = it }
        Categories(cats, cat, tail = {
            Chip(if (inDoor) cat else "الأبواب", inDoor, icon = rememberVectorPainter(Icons.Filled.KeyboardArrowDown), iconAfter = true) { doors = true }
        }) { model.pickHadith(it) }
    }) { room ->
        LazyColumn(Modifier.fillMaxSize(), model.hadithList, PaddingValues(start = 20.dp, end = 20.dp, top = room, bottom = 130.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (cat == ALL && query.isEmpty()) {
                item("top") { TopCard(model.hadiths.top, plan != null, planned.size - left.size, planned.size, onPlan) }
                val due = model.progress.hadith.due(known).size
                if (due > 0) item("due") { DueRow(due) { model.openHadithQuiz(review = true) } }
                Config.hadithOfDay(all.map { it.title }, model.config?.hadithDay)?.let { t -> all.firstOrNull { it.title == t } }?.let { h ->
                    item("day") { Heading("رواية اليوم") }
                    // Its own key: the same narration is in the list below too.
                    item("day one") { HadithRow(model, h) }
                }
                left.firstOrNull()?.let { n ->
                    item("next") { Heading("التالية في خطتك") }
                    item("next one") { HadithRow(model, n) }
                    item("all") { Heading("كل الروايات") }
                }
            }
            items(shown, key = { it.title }) { HadithRow(model, it) }
            if (shown.isEmpty()) item("none") {
                Text(if (cat == LEARNT && query.isEmpty()) "لم تحفظ أي رواية حتى الآن" else "لا توجد رواية فيها هذه الكلمات", color = Theme.sub,
                    textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(top = 40.dp))
            }
        }
    }
}

@Composable
private fun Heading(text: String) = Text(text, color = Theme.sub, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 6.dp))

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun HadithRow(model: AppModel, h: Hadith) {
    val context = LocalContext.current
    var menu by remember { mutableStateOf(false) }
    Box {
    // A long press offers to share it as a picture.
    DropdownMenu(menu, { menu = false }, shape = RoundedCornerShape(14.dp), containerColor = Theme.box) {
        DropdownMenuItem({ Text("مشاركة", color = Theme.ink) }, { menu = false; ShareCard.share(context, h) })
        if (ShareCard.canSave) DropdownMenuItem({ Text("حفظ في الصور", color = Theme.ink) }, { menu = false; ShareCard.save(context, h) })
    }
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(Theme.card)
            .combinedClickable(onClickLabel = "افتحها للتسميع", onLongClickLabel = "مشاركة", onLongClick = { menu = true }) { model.open(h) }
            .padding(16.dp),
        Arrangement.spacedBy(6.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Plain(h.by, Modifier.weight(1f), color = Theme.teal, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            if (model.progress.done(h.title)) Text("حفظتها ✓", color = Theme.gold, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
        }
        Plain(h.text, fontFamily = Theme.amiri, fontSize = 22.sp, lineHeight = 40.sp)
        Plain(h.src, color = Theme.sub, fontSize = 12.sp, lineHeight = 18.sp)
    }
    }
}

@Composable
private fun DueRow(due: Int, onClick: () -> Unit) {
    val shape = RoundedCornerShape(18.dp)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(Theme.card).border(1.dp, Theme.gold.copy(alpha = 0.5f), shape)
            .clickable(role = Role.Button, onClick = onClick).padding(16.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        Icon(Icons.Filled.Refresh, null, tint = Theme.gold, modifier = Modifier.size(24.dp))
        Column(Modifier.weight(1f)) {
            Text("حان وقت المراجعة", fontSize = 15.5.sp, fontWeight = FontWeight.Bold)
            Text("روايات حفظتها وتحتاج أن تسمّعها اليوم: ${arNum(due)}", color = Theme.sub, fontSize = 13.sp, lineHeight = 19.sp)
        }
    }
}

@Composable
private fun TopCard(top: Hadith, planned: Boolean, known: Int, total: Int, onPlan: () -> Unit) {
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(Theme.tealCard).ornament().padding(18.dp),
        Arrangement.spacedBy(6.dp),
    ) {
        Plain(top.by, color = Theme.onTealSoft, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        Plain(top.text, color = Theme.onTeal, fontFamily = Theme.amiri, fontSize = 21.sp, lineHeight = 38.sp)
        Plain(top.src, color = Theme.onTealSoft, fontSize = 12.sp)
        if (planned) Row(Modifier.padding(top = 6.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Bar(known.toFloat() / maxOf(1, total), Color.White.copy(alpha = 0.12f), Modifier.weight(1f), Color(0xFF5FC2A6))
            Text("حفظت ${arNum(known)} من ${arNum(total)}", color = Theme.onTeal, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        }
        val over = planned && known == total
        if (over) Text("ما شاء الله، أتممت خطتك", color = Theme.onTeal, fontFamily = Theme.amiri, fontSize = 20.sp, lineHeight = 32.sp, fontWeight = FontWeight.Bold)
        Box(
            Modifier.padding(top = 6.dp).fillMaxWidth().height(44.dp).clip(RoundedCornerShape(13.dp)).background(Color.White.copy(alpha = 0.12f))
                .clickable(role = Role.Button, onClick = onPlan),
            Alignment.Center,
        ) { Text(if (!planned) "ابدأ حفظ أربعين حديثاً" else if (over) "ابدأ خطة جديدة" else "غيّر خطتي", color = Theme.onTeal, fontSize = 14.5.sp, fontWeight = FontWeight.Bold) }
    }
}

private enum class From { ALL, CATS, OWN }

/** Which narrations to learn: from everything, from some categories, or one by one. */
@Composable
private fun PlanSheet(model: AppModel, round: Int, onDismiss: () -> Unit) {
    val all = model.hadiths.all
    var from by remember { mutableStateOf(From.ALL) }
    var cats by remember { mutableStateOf(emptySet<String>()) }
    var own by remember { mutableStateOf(emptyList<String>()) }
    val chosen = if (from == From.OWN) own
        else HadithPlan.pick(if (from == From.ALL) all else all.filter { it.cat in cats }, round, model.progress::done)
    Dialog(onDismiss, DialogProperties(usePlatformDefaultWidth = false)) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp).heightIn(max = 680.dp).background(Theme.sheet, RoundedCornerShape(24.dp))) {
            Text("ماذا تريد أن تحفظ؟", color = Theme.ink, fontSize = 20.sp, fontWeight = FontWeight.Bold,
                modifier = Modifier.padding(start = 20.dp, end = 20.dp, top = 20.dp, bottom = 12.dp))
            CompositionLocalProvider(LocalContentColor provides Theme.ink) {
                LazyColumn(Modifier.weight(1f, fill = false), contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    item { Choice(from == From.ALL, "مشكّلة من كل الأقسام", "روايات متنوعة من كل قسم") { from = From.ALL } }
                    item { Choice(from == From.CATS, "من أقسام أختارها", "قسم واحد أو أكثر") { from = From.CATS } }
                    if (from == From.CATS) items(all.map { it.cat }.distinct()) { c ->
                        TickRow(c in cats, c, "عدد الروايات: ${arNum(all.count { it.cat == c })}", false) { cats = if (c in cats) cats - c else cats + c }
                    }
                    item { Choice(from == From.OWN, "أختار الروايات بنفسي", "حتى أربعين رواية") { from = From.OWN } }
                    if (from == From.OWN) items(all) { h ->
                        TickRow(h.title in own, h.text, h.by, true) {
                            if (h.title in own) own = own - h.title else if (own.size < HadithPlan.SIZE) own = own + h.title
                        }
                    }
                }
            }
            HairLine()
            Column(Modifier.padding(horizontal = 20.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                if (chosen.isEmpty() && (from == From.ALL || from == From.CATS && cats.isNotEmpty())) Text("حفظت كل الروايات الموجودة هنا.", color = Theme.orange, fontSize = 13.5.sp)
                else Text("عدد الروايات في خطتك: ${arNum(chosen.size)}", color = Theme.sub, fontSize = 13.5.sp)
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    BigButton("إلغاء", Look.OUTLINE, Modifier.weight(1f), onClick = onDismiss)
                    BigButton("ابدأ الحفظ", Look.FILLED, Modifier.weight(1.6f), enabled = chosen.isNotEmpty()) { model.plan(chosen, round); onDismiss() }
                }
            }
        }
    }
}

@Composable
private fun TickRow(on: Boolean, title: String, sub: String, text: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.Checkbox, onClick = onClick).semantics { selected = on }.heightIn(min = 54.dp).padding(horizontal = 14.dp, vertical = 6.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        Tick(on)
        Column(Modifier.weight(1f)) {
            if (text) Plain(title, fontFamily = Theme.amiri, fontSize = 19.sp, lineHeight = 34.sp) else Text(title, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            if (text) Plain(sub, color = Theme.sub, fontSize = 12.5.sp, lineHeight = 17.sp) else Text(sub, color = Theme.sub, fontSize = 12.5.sp, lineHeight = 17.sp)
        }
    }
}

/** Every door of the narrations, in a few groups, with a search: opened from the «الأبواب» chip. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DoorsSheet(model: AppModel, all: List<Hadith>, current: String, onDismiss: () -> Unit) {
    var query by remember { mutableStateOf("") }
    // (In the order the doors first come in the list.)
    val counts = remember(all) { all.groupingBy { it.cat }.eachCount() }
    val groups = model.doorGroups
    val sections = remember(counts, query, groups) {
        val q = AR.stripDiacritics(query).trim()
        Doors.arrange(groups, counts.keys.filter { q.isEmpty() || q in AR.stripDiacritics(it) })
    }
    ModalBottomSheet(onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = Theme.sheet, contentColor = Theme.ink) {
        Column(Modifier.navigationBarsPadding()) {
            Text("الأبواب", color = Theme.ink, fontSize = 21.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(horizontal = 20.dp).semantics { heading() })
            SearchField(query, "ابحث عن باب", Modifier.padding(horizontal = 20.dp, vertical = 12.dp)) { query = it }
            LazyColumn(contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = 24.dp)) {
                val folded = model.settings.foldedDoors.split("\n").toSet()
                for (g in sections) {
                    // Folded only while not searching: a search shows every door it finds.
                    val shut = query.isEmpty() && g.name in folded
                    item("g·" + g.name) {
                        Row(Modifier.fillMaxWidth().padding(top = 8.dp).heightIn(min = 44.dp)
                            .clickable(role = Role.Button) {
                                model.settings.foldedDoors = (if (g.name in folded) folded - g.name else folded + g.name).filter { it.isNotEmpty() }.sorted().joinToString("\n")
                            }.semantics { heading(); stateDescription = if (shut) "مطويّة" else "مفتوحة" },
                            verticalAlignment = Alignment.CenterVertically) {
                            Text(g.name, color = Theme.teal, fontSize = 14.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                            Icon(if (shut) Icons.AutoMirrored.Filled.KeyboardArrowLeft else Icons.Filled.KeyboardArrowDown, null, tint = Theme.teal, modifier = Modifier.size(20.dp))
                        }
                    }
                    items(if (shut) emptyList() else g.cats, key = { g.name + "·" + it }) { door ->
                        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
                            .clickable(role = Role.Button) { model.pickHadith(door); onDismiss() }.semantics { selected = door == current },
                            verticalAlignment = Alignment.CenterVertically) {
                            Text(door, color = Theme.ink, fontSize = 16.sp, modifier = Modifier.weight(1f))
                            Text(arNum(counts[door] ?: 0), color = Theme.sub, fontSize = 13.sp)
                            Icon(Icons.Filled.Check, null, tint = if (door == current) Theme.teal else Color.Transparent,
                                modifier = Modifier.padding(start = 10.dp).size(18.dp))
                        }
                        HairLine()
                    }
                }
                if (sections.isEmpty()) item("none") {
                    Text("لا باب بهذا الاسم", color = Theme.sub, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(top = 40.dp, bottom = 40.dp))
                }
            }
        }
    }
}
