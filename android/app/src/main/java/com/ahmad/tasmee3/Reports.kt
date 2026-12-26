package com.ahmad.tasmee3

import android.content.Context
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
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.Word
import com.ahmad.tasmee3.core.arNum
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.util.UUID

/**
 * Reports go to the control panel, and to the app's Google Form, which fills a sheet and emails
 * the owner. Nothing about the reader is sent.
 * The same form and fields as ios/Tasmee3/Outbox.swift.
 */
private object ReportForm {
    private const val URL_TEXT = "https://docs.google.com/forms/d/e/1FAIpQLScUXCSD4AgS5ZfBLsuKjW4IG1zJHIw_L-4RQkS7AxZmKEzOjw/formResponse"

    /** To the control panel. Sent again after a failure it has the same name, so it's never there twice. */
    private fun toPanel(o: JSONObject, version: String): Boolean {
        fun s(v: String, max: Int) = JSONObject().put("stringValue", v.take(max))
        fun n(v: Long) = JSONObject().put("integerValue", v.toString())
        val f = JSONObject().put("kind", s(o.getString("kind"), 40)).put("note", s(o.optString("note"), 5000))
            .put("app", s("أندرويد $version", 60)).put("at", n(o.getLong("date")))
        for ((k, max) in listOf("text" to 400, "word" to 200, "reason" to 200, "body" to LONGEST)) if (o.has(k)) f.put(k, s(o.getString(k), max))
        if (o.has("seg")) f.put("seg", n(o.getLong("seg")))
        return Cloud.create("reports", o.getString("id"), f)
    }

    fun send(o: JSONObject, version: String): Boolean = toPanel(o, version) && runCatching {
        val body = listOf(
            "entry.1599847490" to o.getString("kind"), "entry.1656215561" to o.optString("text"),
            "entry.1302643095" to if (o.has("seg")) "${o.getInt("seg") + 1}" else "", "entry.1571841049" to o.optString("word"),
            "entry.1890427857" to o.optString("reason"), "entry.1111091750" to o.optString("note"),
            "entry.1081303400" to "أندرويد $version",
        ).joinToString("&") { (k, v) -> k + "=" + URLEncoder.encode(v, "UTF-8") }
        val c = URL(URL_TEXT).openConnection() as HttpURLConnection
        try {
            c.connectTimeout = 15_000
            c.readTimeout = 20_000
            c.doOutput = true
            c.setRequestProperty("Content-Type", "application/x-www-form-urlencoded; charset=utf-8")
            c.outputStream.use { it.write(body.toByteArray()) }
            // A closed form answers 200 too, but from another page.
            c.responseCode == 200 && c.url.path.endsWith("/formResponse")
        } finally { c.disconnect() }
    }.getOrDefault(false)
}

/** The longest text that can be offered to everyone (firestore.rules). */
const val LONGEST = 60_000

/** Reports and suggestions written in the app, kept on the phone until they have been received. */
class Outbox(context: Context, private val scope: CoroutineScope) {
    private val file = File(context.filesDir, "reports.json")
    private val version = runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull().orEmpty()
    var items by mutableStateOf(runCatching { JSONArray(file.readText()).let { a -> List(a.length()) { i -> a.getJSONObject(i).also { if (!it.has("id")) it.put("id", UUID.randomUUID().toString()) } } } }.getOrDefault(emptyList()))
        private set
    var sending by mutableStateOf(false)
        private set

    fun addWord(text: String, w: Word, reason: String, note: String) = add(JSONObject().put("kind", "كلمة").put("text", text)
        .put("seg", w.seg).put("word", w.txt).put("reason", reason).put("note", note))

    fun addNote(kind: String, note: String) = add(JSONObject().put("kind", kind).put("note", note))

    /** A text of the reader's own, offered to be published to everyone: looked over in the control panel. */
    fun addText(t: TextItem, note: String) = add(JSONObject().put("kind", "نص مقترح").put("text", t.title).put("note", note)
        .put("body", t.lines.joinToString("\n")))

    private fun add(o: JSONObject) { save(items + o.put("date", System.currentTimeMillis()).put("id", UUID.randomUUID().toString())); flush() }
    fun clear() = save(emptyList())

    /** Sends what is waiting, oldest first; what fails stays for the next time and holds up nothing behind it. */
    fun flush() {
        if (sending || items.isEmpty()) return
        sending = true
        scope.launch {
            val tried = mutableSetOf<String>()
            while (true) {
                val o = items.firstOrNull { it.getString("id") !in tried } ?: break
                tried += o.getString("id")
                if (withContext(Dispatchers.IO) { ReportForm.send(o, version) }) save(items.filter { it !== o })
            }
            sending = false
        }
    }

    private fun save(l: List<JSONObject>) {
        items = l
        val next = File(file.path + ".new")
        next.writeText(JSONArray(l).toString())
        next.renameTo(file)
    }
}

private val reasons = listOf("أنطقها صحيحة ولا يلتقطها الميكروفون", "تُحسب خطأً مع أنني نطقتها صحيحة", "خطأ في كتابة الكلمة أو تشكيلها", "كلمة ناقصة أو زائدة", "سبب آخر")

/** «إبلاغ عن كلمة»: what is wrong with this word? */
@Composable
fun ReportSheet(outbox: Outbox, text: String, word: Word, onDismiss: () -> Unit) {
    var reason by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf("") }
    NoteSheet(outbox, "إبلاغ عن كلمة", reason != null && (reason != reasons.last() || note.isNotBlank()),
        { outbox.addWord(text, word, reason.orEmpty(), note.trim()) }, onDismiss) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Plain(word.txt, fontFamily = Theme.amiri, fontSize = 34.sp, lineHeight = 54.sp)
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
        Field(note, "اكتب التفاصيل إن أردت (اختياري)", { note = it }, singleLine = false, minHeight = 48)
    }
}

/** «تواصل معنا»: a suggestion, a problem or a complaint. */
@Composable
fun SuggestSheet(outbox: Outbox, onDismiss: () -> Unit) {
    var kind by remember { mutableStateOf("اقتراح") }
    var note by remember { mutableStateOf("") }
    NoteSheet(outbox, "تواصل معنا", note.isNotBlank(), { outbox.addNote(kind, note.trim()) }, onDismiss) {
        Segments(listOf("اقتراح", "مشكلة", "شكوى").map { it to it }, kind) { kind = it }
        Field(note, "اكتب لنا ما لديك…", { note = it }, singleLine = false, minHeight = 150)
    }
}

/** «اقترح نشره للجميع»: a text the reader added, sent to the control panel to be looked over there. */
@Composable
fun OfferTextSheet(outbox: Outbox, item: TextItem, onDismiss: () -> Unit) {
    var source by remember { mutableStateOf("") }
    var name by remember { mutableStateOf("") }
    NoteSheet(outbox, "اقترح نشر النص", true, {
        outbox.addText(item, listOf("المصدر" to source.trim(), "الاسم" to name.trim()).filter { it.second.isNotEmpty() }.joinToString("\n") { "${it.first}: ${it.second}" })
    }, onDismiss, "جارٍ إرسال النص…", "وصلنا النص، شكراً لك", "حُفظ اقتراحك",
        "يصلنا النص وعنوانه وما كتبته هنا، من دون بريدك أو حسابك، ويمرّ العنوان وما كتبته عبر نماذج Google. نراجعه، وقد ننشره للجميع في التطبيق.") {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            TitleText(item.title, 24f)
            Text("${arNum(item.lines.sumOf { AR.wordCount(it) })} كلمة", color = Theme.sub, fontSize = 13.sp)
        }
        Field(source, "من أين النص؟ كتاب أو رابط، إن كنت تعرفه", { source = it }, singleLine = false, minHeight = 48)
        Field(name, "اسمك، إن أردت (اختياري)", { name = it })
    }
}

/** A sheet with its fields and a send button, that then says whether it arrived. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun NoteSheet(outbox: Outbox, title: String, ready: Boolean, onSave: () -> Unit, onDismiss: () -> Unit,
                      sending: String = "جارٍ إرسال ملاحظتك…", arrived: String = "وصلتنا ملاحظتك، شكراً لك", kept: String = "حُفظت ملاحظتك",
                      footer: String = "تصلنا ملاحظتك عبر نموذج Google، من دون اسمك أو بريدك الإلكتروني.", content: @Composable () -> Unit) {
    var saved by remember { mutableStateOf(false) }
    ModalBottomSheet(onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = Theme.sheet, contentColor = Theme.ink) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 16.dp).navigationBarsPadding().imePadding(),
            Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
            Text(title, Modifier.fillMaxWidth(), fontSize = 20.sp, fontWeight = FontWeight.Bold)
            if (saved) {
                if (outbox.sending) {
                    CircularProgressIndicator(Modifier.padding(top = 10.dp).size(52.dp), color = Theme.teal)
                    Text(sending, fontSize = 17.sp, fontWeight = FontWeight.Bold)
                } else if (outbox.items.isEmpty()) {
                    Icon(Icons.Filled.CheckCircle, null, tint = Theme.teal, modifier = Modifier.padding(top = 10.dp).size(52.dp))
                    Text(arrived, fontSize = 17.sp, fontWeight = FontWeight.Bold)
                } else {
                    Text(kept, Modifier.padding(top = 10.dp), fontSize = 17.sp, fontWeight = FontWeight.Bold)
                    Text("تعذّر الإرسال الآن. سنعيد المحاولة عندما تفتح التطبيق مع توفّر الإنترنت.", color = Theme.sub, fontSize = 14.sp, textAlign = TextAlign.Center)
                }
                BigButton("تم", Look.FILLED, Modifier.fillMaxWidth(), onClick = onDismiss)
            } else {
                content()
                BigButton("إرسال", Look.FILLED, Modifier.fillMaxWidth(), enabled = ready) { onSave(); saved = true }
                Text(footer, color = Theme.sub, fontSize = 12.sp, textAlign = TextAlign.Center)
            }
        }
    }
}
