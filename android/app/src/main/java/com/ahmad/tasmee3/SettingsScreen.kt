package com.ahmad.tasmee3

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.arNum
import kotlin.math.roundToInt

@Composable
fun SettingsScreen(model: AppModel) {
    val set = model.settings
    val clipboard = LocalClipboardManager.current
    var copied by remember { mutableStateOf(false) }
    var suggesting by remember { mutableStateOf(false) }
    var clearing by remember { mutableStateOf(false) }
    val context = LocalContext.current
    if (suggesting) SuggestSheet(model.outbox) { suggesting = false }
    if (clearing) Confirm("تمسح الملاحظات المحفوظة؟", "امسح", onYes = { model.outbox.clear() }, onDismiss = { clearing = false })
    Column(Modifier.fillMaxSize().background(Theme.bg).statusBarsPadding().navigationBarsPadding()) {
        ScreenTitle("الإعدادات") { model.close() }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp), Arrangement.spacedBy(22.dp)) {
            Section("المظهر") {
                Segments(listOf(0 to "مثل التلفون", 1 to "فاتح", 2 to "داكن"), set.look) { set.look = it }
            }
            Section("حجم الخط") {
                Card(Modifier.padding(16.dp)) {
                    val sample = "اَلسَّلامُ عَلَيْكَ يَا أَبَا عَبْدِ اللهِ"
                    Text(if (set.tashkeel) sample else AR.stripDiacritics(sample), fontFamily = Theme.amiri, maxLines = 1, softWrap = false,
                        fontSize = with(LocalDensity.current) { set.fontSize.dp.toSp() }, lineHeight = with(LocalDensity.current) { 64.dp.toSp() })
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("أ", color = Theme.sub, fontFamily = Theme.amiri, fontSize = 16.sp)
                        Slider(set.fontSize.toFloat(), { set.fontSize = it.roundToInt() }, Modifier.weight(1f), valueRange = 20f..38f,
                            colors = SliderDefaults.colors(thumbColor = Theme.ink, activeTrackColor = Theme.teal, inactiveTrackColor = Theme.box))
                        Text("أ", color = Theme.sub, fontFamily = Theme.amiri, fontSize = 28.sp)
                    }
                }
            }
            Section("الكشف بعد القراءة") {
                Segments(listOf(false to "كلمة كلمة", true to "الجملة كاملة"), set.bySentence) { set.bySentence = it }
                Text(if (set.bySentence) "تظهر كلمات المقطع كلها لما تكمّله، عشان ما تشوف وانت تقرا." else "تظهر كل كلمة بعد ما تقراها.",
                    color = Theme.sub, fontSize = 12.5.sp)
            }
            Section("القراءة") {
                Card {
                    ToggleRow("إظهار التشكيل", "الحركات على الكلمات", set.tashkeel) { set.tashkeel = it }
                    HairLine()
                    ToggleRow("نغمة البداية", "نغمة خفيفة لما يبدأ الميكروفون يسمع. ما تطلع إذا التلفون صامت", set.tone) { set.tone = it }
                    HairLine()
                    ToggleRow("اهتزاز عند الخطأ", "التلفون يهتز لما تغلط بكلمة", set.haptics) { set.haptics = it }
                }
            }
            Section("تواصل معنا") {
                Card {
                    LinkRow("اقتراح أو مشكلة أو شكوى", Theme.ink) { suggesting = true }
                    if (model.outbox.items.isNotEmpty()) {
                        HairLine()
                        LinkRow("أرسل ملاحظاتك المحفوظة (${arNum(model.outbox.items.size)})", Theme.teal) { model.outbox.share(context) }
                        HairLine()
                        LinkRow("امسح الملاحظات المحفوظة", Theme.red) { clearing = true }
                    }
                }
                Text("إذا كلمة فيها مشكلة، اضغط عليها مطوّلاً وانت تقرا واختر «إبلاغ عن الكلمة».", color = Theme.sub, fontSize = 12.5.sp, lineHeight = 18.sp)
            }
            Section("مساعدة") {
                Card {
                    Help("كيف أسمّع؟", "اختر نص، اضغط الميكروفون واقرا من حفظك. كل كلمة تقولها صح تظهر. إذا علقت اضغط «تلميح» عشان يطلع أول حرف، أو «اكشف الكلمة».")
                    HairLine()
                    Help("وش معنى الألوان؟", "لون الكتابة العادي: قريتها صح. الأحمر: غلط. البرتقالي: التطبيق ما سمعها وكمّل. الرمادي: نص اختياري بين [ ]. الأصفر: كلمات غلطت فيها قبل.")
                    HairLine()
                    Help("أبي أقرا والنص ظاهر", "اضغط «إظهار الكل» وبعدها الميكروفون. النص يطلع كله، والكلمة اللي وصلتها تتظلل وتمشي معك.")
                    HairLine()
                    Help("ليش بعض الكلمات برتقالية؟", "يمكن قلتها صح والتلفون ما فهمها، خصوصاً الكلمات النادرة. راجعها في «مراجعة» وتأكد منها.")
                    HairLine()
                    Help("وش هو «اختبرني»؟", "يطلع لك بداية مقطع من مكان عشوائي وانت تكمّله من حفظك. كل كلمة تكشفها تنحسب غلط، وفي الآخر تشوف نتيجتك وتعيد الأسئلة اللي غلطت فيها.")
                    HairLine()
                    Help("النطاق والمراجعة", "من «النطاق» تقدر تسمّع مقاطع معينة بس. وبعد ما تخلص، «راجع الأخطاء» يعيد لك المقاطع اللي غلطت فيها.")
                }
            }
            Section("متقدم") {
                Card {
                    ToggleRow("تلميح النص المتوقع", "يساعد التلفون يتعرف على الكلمات النادرة", set.useHints) { set.useHints = it }
                    HairLine()
                    ToggleRow("التعرف بدون إنترنت", "إذا كانت العربية منزّلة في التلفون، وغالباً أقل دقة", set.offline) { set.offline = it }
                    HairLine()
                    ToggleRow("تخطي تلقائي للكلمات الضائعة", null, set.autoSkip) { set.autoSkip = it }
                    HairLine()
                    val log = model.live.now.log
                    Row(Modifier.fillMaxWidth().clickable { clipboard.setText(AnnotatedString(log.joinToString("\n"))); copied = true }
                        .padding(horizontal = 16.dp).heightIn(min = 54.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(if (copied) "نسخت السجل ✓" else "نسخ سجل الجلسة", Modifier.weight(1f), fontSize = 15.sp)
                        Text("${arNum(log.size)} حدث", color = Theme.sub, fontSize = 12.5.sp)
                    }
                }
            }
        }
    }
}

@Composable
private fun Card(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth().background(Theme.card, RoundedCornerShape(16.dp)).then(modifier)) { content() }
}

@Composable
private fun LinkRow(text: String, color: androidx.compose.ui.graphics.Color, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp).heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(text, color = color, fontSize = 15.sp)
    }
}

@Composable
private fun ToggleRow(title: String, sub: String?, on: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().clickable { onChange(!on) }.padding(horizontal = 16.dp, vertical = 8.dp).heightIn(min = 44.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 15.sp)
            if (sub != null) Text(sub, color = Theme.sub, fontSize = 12.sp, lineHeight = 17.sp)
        }
        Toggle(on, onChange = onChange)
    }
}

@Composable
private fun Help(question: String, answer: String) {
    var open by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().clickable { open = !open }.padding(horizontal = 16.dp)) {
        Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(question, Modifier.weight(1f), fontSize = 15.sp, fontWeight = if (open) FontWeight.SemiBold else FontWeight.Normal)
            Icon(Icons.Filled.KeyboardArrowDown, null, tint = Theme.sub, modifier = Modifier.size(20.dp).rotate(if (open) 180f else 0f))
        }
        AnimatedVisibility(open) { Text(answer, Modifier.padding(bottom = 14.dp), color = Theme.soft, fontSize = 14.sp, lineHeight = 24.sp) }
    }
}
