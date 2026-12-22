package com.ahmad.tasmee3

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.UserText
import com.ahmad.tasmee3.core.arNum

/** «أضف نصاً»: paste a text, give it a title and a category, and start reading it. */
@Composable
fun AddTextScreen(model: AppModel) {
    var title by rememberSaveable { mutableStateOf("") }
    var cat by rememberSaveable { mutableStateOf(MINE) }
    var body by rememberSaveable { mutableStateOf("") }
    val segs = remember(body) { UserText.segments(body) }
    val words = remember(segs) { segs.sumOf { AR.wordCount(it) } }
    val clean = title.trim()
    val taken = model.texts.any { it.title == clean }

    Column(Modifier.fillMaxSize().background(Theme.bg).readable().statusBarsPadding().navigationBarsPadding().imePadding()) {
        ScreenTitle("أضف نصاً") { model.close() }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp), Arrangement.spacedBy(18.dp)) {
            Section("العنوان") {
                Field(title, "مثل: الخطبة الفدكية", { title = it }, error = taken)
                if (taken) Text("يوجد نص بهذا العنوان، اختر عنواناً آخر", color = Theme.red, fontSize = 12.5.sp)
            }
            Section("التصنيف") {
                FloatingBar { Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(5.dp), Arrangement.spacedBy(2.dp)) {
                    for (c in model.addCats) Chip(c, on = c == cat) { cat = c }
                } }
            }
            Section("النص") {
                Field(body, "الصق النص هنا. كل سطر مقطع، وإذا لصقته كتلة واحدة فسيُقسَّم تلقائياً عند الفواصل.", { body = it },
                    singleLine = false, style = TextStyle(fontFamily = Theme.amiri, fontSize = 20.sp, lineHeight = 34.sp))
                if (segs.isNotEmpty()) {
                    if (words == 0) Text("لا توجد كلمات عربية في النص", color = Theme.red, fontSize = 12.5.sp)
                    else Text("${arNum(segs.size)} مقطع · ${arNum(words)} كلمة", color = Theme.sub, fontSize = 12.5.sp)
                }
            }
            Text("راجع النص من مصدر موثوق قبل التسميع. يمكنك وضع الكلمات الاختيارية بين [ ].", color = Theme.noteInk, fontSize = 13.sp,
                modifier = Modifier.fillMaxWidth().background(Theme.noteBg, RoundedCornerShape(12.dp)).padding(12.dp))
        }
        BottomButtons {
            BigButton("استخدم النص", Look.FILLED, Modifier.weight(1.6f), enabled = clean.isNotEmpty() && !taken && words > 0) {
                model.add(TextItem(cat, clean, segs))
            }
            BigButton("إلغاء", Look.OUTLINE, Modifier.weight(1f)) { model.close() }
        }
    }
}
