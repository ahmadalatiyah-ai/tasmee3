package com.ahmad.tasmee3

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.arNum
import org.json.JSONObject

/**
 * Short narrations to learn by heart, from hadith.json (the iOS app's file): kept word for
 * word as in the books named in [src].
 */
class Hadith(val title: String, val by: String, val text: String, val src: String) {
    val item get() = TextItem("الروايات", title, listOf(text))
}

/** [top]: why to learn forty, shown above the list with its own source. */
class Hadiths(val top: Hadith, val all: List<Hadith>) {
    companion object {
        fun parse(json: String): Hadiths {
            fun one(o: JSONObject) = Hadith(o.optString("title"), o.getString("by"), o.getString("text"), o.getString("src"))
            val o = JSONObject(json)
            val a = o.getJSONArray("items")
            return Hadiths(one(o.getJSONObject("top")), List(a.length()) { one(a.getJSONObject(it)) })
        }

        fun load(context: Context) = parse(context.assets.open("hadith.json").bufferedReader().use { it.readText() })
    }
}

/**
 * «الروايات»: how many are known by heart, and the list. Reciting one to its end without
 * uncovering it makes it known.
 */
@Composable
fun HadithList(model: AppModel, modifier: Modifier) {
    // Progress that came from the account shows at once.
    model.progress.weakVersion
    val all = model.hadiths.all
    LazyColumn(modifier.fillMaxWidth(), model.hadithList, PaddingValues(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 30.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item("top") { TopCard(model.hadiths.top, all.count { model.progress.done(it.title) }, all.size) }
        items(all, key = { it.title }) { h ->
            Column(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(Theme.card)
                    .clickable(onClickLabel = "افتحها للتسميع") { model.open(h) }.padding(16.dp),
                Arrangement.spacedBy(6.dp),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(h.by, Modifier.weight(1f), color = Theme.teal, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                    if (model.progress.done(h.title)) Text("حفظتها ✓", color = Theme.gold, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold)
                }
                Text(h.text, fontFamily = Theme.amiri, fontSize = 22.sp, lineHeight = 40.sp)
                Text(h.src, color = Theme.sub, fontSize = 12.sp, lineHeight = 18.sp)
            }
        }
    }
}

@Composable
private fun TopCard(top: Hadith, known: Int, total: Int) {
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(Theme.tealCard).ornament().padding(18.dp),
        Arrangement.spacedBy(6.dp),
    ) {
        Text(top.by, color = Theme.onTealSoft, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        Text(top.text, color = Theme.onTeal, fontFamily = Theme.amiri, fontSize = 21.sp, lineHeight = 38.sp)
        Text(top.src, color = Theme.onTealSoft, fontSize = 12.sp)
        Row(Modifier.padding(top = 6.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Bar(known.toFloat() / total, Color.White.copy(alpha = 0.12f), Modifier.weight(1f), Color(0xFF5FC2A6))
            Text("حفظت ${arNum(known)} من ${arNum(total)}", color = Theme.onTeal, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        }
    }
}
