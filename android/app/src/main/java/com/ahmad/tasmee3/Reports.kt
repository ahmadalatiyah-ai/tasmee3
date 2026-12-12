package com.ahmad.tasmee3

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.Word
import com.ahmad.tasmee3.core.arNum
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Reports and suggestions written in the app, kept on the phone until the reader sends them. */
class Outbox(context: Context) {
    private val file = File(context.filesDir, "reports.json")
    private val version = runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull().orEmpty()
    var items by mutableStateOf(runCatching { JSONArray(file.readText()).let { a -> List(a.length()) { a.getJSONObject(it) } } }.getOrDefault(emptyList()))
        private set

    fun addWord(text: String, w: Word, reason: String, note: String) = add(JSONObject().put("kind", "كلمة").put("text", text)
        .put("seg", w.seg).put("word", w.txt).put("reason", reason).put("note", note))

    fun addNote(kind: String, note: String) = add(JSONObject().put("kind", kind).put("note", note))

    private fun add(o: JSONObject) = save(items + o.put("date", System.currentTimeMillis()))
    fun clear() = save(emptyList())

    private fun save(l: List<JSONObject>) {
        items = l
        val next = File(file.path + ".new")
        next.writeText(JSONArray(l).toString())
        next.renameTo(file)
    }

    fun share(context: Context) {
        val body = "ملاحظات على تطبيق تسميع (أندرويد $version)\n\n" + items.joinToString("\n\n") { o ->
            listOfNotNull(
                "[${o.getString("kind")}]",
                if (o.has("word")) "«${o.getString("word")}» — ${o.getString("text")}، مقطع ${arNum(o.getInt("seg") + 1)}" else null,
                o.optString("reason").ifEmpty { null }, o.optString("note").ifEmpty { null },
            ).joinToString("\n")
        }
        context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, body), null))
    }
}

private val reasons = listOf("أقولها صح وما يلقطها الميكروفون", "تنحسب غلط وأنا قايلها صح", "الكلمة أو التشكيل مكتوب غلط", "كلمة ناقصة أو زايدة", "شي ثاني")

/** «إبلاغ عن كلمة»: what is wrong with this word? */
@Composable
fun ReportSheet(outbox: Outbox, text: String, word: Word, onDismiss: () -> Unit) {
    var reason by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf("") }
    NoteSheet(outbox, "إبلاغ عن كلمة", reason != null && (reason != reasons.last() || note.isNotBlank()),
        { outbox.addWord(text, word, reason.orEmpty(), note.trim()) }, onDismiss) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(word.txt, fontFamily = Theme.amiri, fontSize = 34.sp, lineHeight = 54.sp)
            TitleText(text, 13f, ui = true, color = Theme.sub)
        }
        for (r in reasons) {
            val on = r == reason
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(if (on) Theme.tealBg else Theme.card)
                .clickable(role = Role.RadioButton) { reason = r }.semantics { selected = on }.padding(horizontal = 14.dp).heightIn(min = 46.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Text(r, Modifier.weight(1f), fontSize = 15.sp, fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal)
                Box(Modifier.size(20.dp).border(if (on) 6.dp else 2.dp, if (on) Theme.teal else Theme.faint, CircleShape))
            }
        }
        Field(note, "اكتب تفاصيل إذا تبي (اختياري)", { note = it }, singleLine = false, minHeight = 48)
    }
}

/** «تواصل معنا»: a suggestion, a problem or a complaint. */
@Composable
fun SuggestSheet(outbox: Outbox, onDismiss: () -> Unit) {
    var kind by remember { mutableStateOf("اقتراح") }
    var note by remember { mutableStateOf("") }
    NoteSheet(outbox, "تواصل معنا", note.isNotBlank(), { outbox.addNote(kind, note.trim()) }, onDismiss) {
        Segments(listOf("اقتراح", "مشكلة", "شكوى").map { it to it }, kind) { kind = it }
        Field(note, "اكتب لنا اللي ببالك…", { note = it }, singleLine = false, minHeight = 150)
    }
}

/** A sheet with its fields and a save button, that then says it was saved. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun NoteSheet(outbox: Outbox, title: String, ready: Boolean, onSave: () -> Unit, onDismiss: () -> Unit, content: @Composable () -> Unit) {
    val context = LocalContext.current
    var saved by remember { mutableStateOf(false) }
    ModalBottomSheet(onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = Theme.sheet, contentColor = Theme.ink) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 16.dp).navigationBarsPadding().imePadding(),
            Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
            Text(title, Modifier.fillMaxWidth(), fontSize = 20.sp, fontWeight = FontWeight.Bold)
            if (saved) {
                Icon(Icons.Filled.CheckCircle, null, tint = Theme.teal, modifier = Modifier.padding(top = 10.dp).size(52.dp))
                Text("انحفظت ملاحظتك، شكراً لك", fontSize = 17.sp, fontWeight = FontWeight.Bold)
                Text("تقدر ترسلها لنا الحين، أو بعدين من الإعدادات.", color = Theme.sub, fontSize = 14.sp, textAlign = TextAlign.Center)
                BigButton("أرسلها لنا", Look.FILLED, Modifier.fillMaxWidth()) { outbox.share(context); onDismiss() }
                BigButton("بعدين", Look.OUTLINE, Modifier.fillMaxWidth(), onClick = onDismiss)
            } else {
                content()
                BigButton("حفظ", Look.FILLED, Modifier.fillMaxWidth(), enabled = ready) { onSave(); saved = true }
            }
        }
    }
}
