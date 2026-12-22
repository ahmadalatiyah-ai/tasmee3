package com.ahmad.tasmee3

import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.arNum

/** First words of a segment, plain. */
fun opening(line: String, words: Int): String =
    AR.stripDiacritics(line).replace("[", "").replace("]", "").split(' ').filter { it.isNotEmpty() }.take(words).joinToString(" ")

/** «النطاق والتقدم»: read only some segments, pick up where you stopped, or start over. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RangeSheet(model: AppModel, item: TextItem, onDismiss: () -> Unit) {
    val total = model.wordCounts[item.title] ?: 0
    val saved = if (model.progress.done(item.title)) 0 else model.progress.pos(item.title)
    var from by remember { mutableIntStateOf(model.range?.first ?: 0) }
    var to by remember { mutableIntStateOf(model.range?.last ?: (item.lines.size - 1)) }
    var picking by remember { mutableStateOf<Boolean?>(null) }   // true: from, false: to
    var clearing by remember { mutableStateOf(false) }
    var forgetting by remember { mutableStateOf(false) }
    // How many words are marked in this text, and how many of them time after time.
    val chronic = remember(item.title, model.progress.weakVersion) { model.progress.chronic(item.title) }
    val marked = remember(item.title, model.progress.weakVersion) { (model.progress.weak(item.title) + chronic).size }
    val labels = remember(item.title) { item.lines.mapIndexed { i, l -> "${arNum(i + 1)} — ${opening(l, 4)}" } }
    val chosen = minOf(from, to)..maxOf(from, to)
    fun go(act: () -> Unit) { onDismiss(); act() }

    ModalBottomSheet(onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = Theme.sheet, contentColor = Theme.ink) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 16.dp).navigationBarsPadding(), Arrangement.spacedBy(14.dp)) {
            Text("النطاق والتقدم", fontSize = 20.sp, fontWeight = FontWeight.Bold)
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                SegmentRow("من مقطع", labels.getOrElse(from) { "" }) { picking = true }
                SegmentRow("إلى مقطع", labels.getOrElse(to) { "" }) { picking = false }
            }
            val size = "النص فيه ${arNum(item.lines.size)} مقطعاً"
            Text(if (saved > 0) "توقّفت عند الكلمة ${arNum(saved)} من ${arNum(total)} · $size" else size, color = Theme.sub, fontSize = 13.sp)
            Row(Modifier.fillMaxWidth().background(Theme.bg, RoundedCornerShape(14.dp)).toggleable(model.settings.highlightWeak, role = Role.Switch) { model.settings.highlightWeak = it }
                .padding(horizontal = 14.dp).heightIn(min = 52.dp),
                Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                Text("تظليل الكلمات الضعيفة", fontSize = 14.5.sp)
                Text("بالأصفر", color = Theme.weakInk, fontSize = 14.5.sp, modifier = Modifier.background(Theme.weakBg, RoundedCornerShape(5.dp)).padding(horizontal = 6.dp))
                Spacer(Modifier.weight(1f))
                Toggle(model.settings.highlightWeak, Theme.gold, null)
            }
            if (marked > 0) Row(Modifier.fillMaxWidth().background(Theme.bg, RoundedCornerShape(14.dp)).padding(horizontal = 14.dp, vertical = 8.dp),
                Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                    Text("كلمات أخطأت فيها: ${arNum(marked)}", fontSize = 14.5.sp)
                    if (chronic.isNotEmpty()) Text("منها ${arNum(chronic.size)} تتكرّر، تبقى حمراء حتى تقرأها صحيحة في ثلاثة أيام", color = Theme.red, fontSize = 12.5.sp)
                }
                Text("امسح أخطائي", color = Theme.red, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.clip(RoundedCornerShape(12.dp)).border(1.dp, Theme.redLine, RoundedCornerShape(12.dp))
                        .clickable(role = Role.Button) { forgetting = true }.padding(horizontal = 12.dp, vertical = 13.dp))
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                BigButton("ابدأ النطاق", Look.FILLED, Modifier.weight(1f)) { go { model.readRange(chosen) } }
                BigButton("اختبرني فيه", Look.TEAL, Modifier.weight(1f)) { go { model.openQuiz(chosen) } }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                BigButton("من حيث توقّفت", Look.OUTLINE, Modifier.weight(1f), enabled = saved > 0, size = 13.5f) { go { model.readWhole(resume = true) } }
                BigButton("النص كاملاً", Look.OUTLINE, Modifier.weight(1f), size = 13.5f) { go { model.readWhole(resume = false) } }
                BigButton("مسح التقدم", Look.DANGER, Modifier.weight(1f), size = 13.5f) { clearing = true }
            }
        }
    }
    picking?.let { first ->
        PickList(if (first) "من مقطع" else "إلى مقطع", labels, if (first) from else to,
            onPick = { if (first) from = it else to = it }, onDismiss = { picking = null })
    }
    if (clearing) Confirm("هل تريد مسح موضع توقّفك في «${item.title}»؟", "مسح التقدم",
        onYes = { go { model.clearProgress() } }, onDismiss = { clearing = false })
    if (forgetting) Confirm("هل تريد مسح أخطائك في «${item.title}»؟", "امسح أخطائي في هذا النص",
        onYes = { go { model.progress.forget(item.title) } }, onDismiss = { forgetting = false })
}

@Composable
fun Toggle(on: Boolean, color: Color = Theme.teal, onChange: ((Boolean) -> Unit)?) = Switch(on, onChange, colors = SwitchDefaults.colors(
    checkedTrackColor = color, checkedThumbColor = Color.White, checkedBorderColor = color,
    uncheckedTrackColor = Theme.box, uncheckedThumbColor = Theme.sub, uncheckedBorderColor = Theme.line))

@Composable
private fun SegmentRow(title: String, value: String, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Theme.bg).clickable(onClick = onClick)
        .padding(horizontal = 14.dp).heightIn(min = 52.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Text(title, fontSize = 15.sp)
        Plain(value, Modifier.weight(1f), color = Theme.tealSoft, fontSize = 15.sp, textAlign = TextAlign.End, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Icon(Icons.Filled.ArrowDropDown, null, tint = Theme.sub, modifier = Modifier.size(20.dp))
    }
}
