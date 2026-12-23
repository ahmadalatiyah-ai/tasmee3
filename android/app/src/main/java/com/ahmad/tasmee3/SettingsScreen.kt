package com.ahmad.tasmee3

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.selection.toggleable
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.foundation.layout.Box
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.ui.text.style.TextAlign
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
import androidx.compose.material3.AlertDialog
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.semantics.Role
import kotlinx.coroutines.launch
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.ui.platform.LocalContext
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.Amal
import com.ahmad.tasmee3.core.Session
import com.ahmad.tasmee3.core.arNum
import kotlin.math.roundToInt

@Composable
fun SettingsScreen(model: AppModel) {
    var sources by remember { mutableStateOf(false) }
    Box(Modifier.fillMaxSize()) {
        Settings(model) { sources = true }
        if (sources) Sources { sources = false }
    }
}

@Composable
private fun Settings(model: AppModel, onSources: () -> Unit) {
    val set = model.settings
    val clipboard = LocalClipboardManager.current
    var copied by remember { mutableStateOf(false) }
    var suggesting by remember { mutableStateOf(false) }
    var clearing by remember { mutableStateOf(false) }
    if (suggesting) SuggestSheet(model.outbox) { suggesting = false }
    var learned by remember { mutableStateOf(Session.HeardMemory.count) }
    var forgetting by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf(false) }
    /** Whether what the reader contributed was deleted, once they asked. */
    var removed by remember { mutableStateOf<Boolean?>(null) }
    val scope = rememberCoroutineScope()
    if (forgetting) Confirm("هل تريد أن ينسى التطبيق ما تعلّمه من صوتك؟", "انسَ", onYes = { Session.HeardMemory.forget(); learned = 0 }, onDismiss = { forgetting = false })
    if (removing) Confirm("هل تريد حذف كل ما أرسلته من تسجيلات؟", "احذف", onYes = { scope.launch { removed = model.contribute.forget() } }, onDismiss = { removing = false })
    if (clearing) Confirm("هل تريد مسح الملاحظات التي لم تُرسل؟", "مسح", onYes = { model.outbox.clear() }, onDismiss = { clearing = false })
    Column(Modifier.fillMaxSize().background(Theme.bg).readable().statusBarsPadding().navigationBarsPadding()) {
        ScreenTitle("الإعدادات") { model.close() }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 8.dp), Arrangement.spacedBy(22.dp)) {
            if (!model.off("accounts")) Section("الحساب") {
                Card { LinkRow(model.account.email ?: "سجّل الدخول لحفظ تقدّمك على كل أجهزتك", Theme.ink) { model.show(Screen.ACCOUNT) } }
            }
            Section("المظهر") {
                Segments(listOf(0 to "تلقائي", 1 to "فاتح", 2 to "داكن"), set.look) { set.look = it }
            }
            Section("حجم الخط") {
                Card(Modifier.padding(16.dp)) {
                    val sample = "اَلسَّلامُ عَلَيْكَ يَا أَبَا عَبْدِ اللهِ"
                    Plain(if (set.tashkeel) sample else AR.stripDiacritics(sample), fontFamily = Theme.amiri, maxLines = 1, softWrap = false,
                        fontSize = with(LocalDensity.current) { set.fontSize.dp.toSp() }, lineHeight = with(LocalDensity.current) { 64.dp.toSp() })
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("أ", color = Theme.sub, fontFamily = Theme.amiri, fontSize = 16.sp)
                        Slider(set.fontSize.toFloat(), { set.fontSize = it.roundToInt() }, Modifier.weight(1f).semantics { contentDescription = "حجم الخط ${arNum(set.fontSize)}" }, valueRange = Settings.FONT_RANGE.first.toFloat()..Settings.FONT_RANGE.last.toFloat(),
                            colors = SliderDefaults.colors(thumbColor = Theme.ink, activeTrackColor = Theme.teal, inactiveTrackColor = Theme.box))
                        Text("أ", color = Theme.sub, fontFamily = Theme.amiri, fontSize = 28.sp)
                        // (The number itself: the size is matched to the control panel's by it, not by eye.)
                        Text(arNum(set.fontSize), color = Theme.ink, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
            Section("خط القرآن الكريم") {
                Segments(listOf("khatt" to "الخط الرقمي", "hafs" to "مصحف المدينة", "amiri" to "أميري"),
                    if (set.quranFont == "amiri" || set.quranFont == "hafs") set.quranFont else "khatt") { set.quranFont = it }
                Plain(if (set.quranFont == "amiri") "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ" else "بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ", color = Theme.ink, fontFamily = Theme.quran(set.quranFont), fontSize = 24.sp,
                    textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
            }
            Section("الكشف بعد القراءة") {
                Segments(listOf(false to "كلمة بكلمة", true to "الجملة كاملة"), set.bySentence) { set.bySentence = it }
                Text(if (set.bySentence) "تظهر كلمات المقطع كلها بعد إتمامه، كي لا تراها أثناء القراءة." else "تظهر كل كلمة بعد أن تقرأها.",
                    color = Theme.sub, fontSize = 12.5.sp)
            }
            Section("القراءة") {
                Card {
                    ToggleRow("إظهار التشكيل", "الحركات على الكلمات", set.tashkeel) { set.tashkeel = it }
                    HairLine()
                    ToggleRow("الأسطر متصلة", "يُعرض النص فقرةً متصلة كما في الكتاب، وعلى أول كل مقطع رقمه الصغير", set.joined) { set.joined = it }
                    HairLine()
                    Column(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp)) {
                        Text("النص عند فتحه", color = Theme.ink, fontSize = 15.sp)
                        Text("«تلقائي»: ظاهر حتى تحفظه، ومخفي بعد أن تبدأ تسميعه", color = Theme.sub, fontSize = 12.sp)
                        Segments(listOf("auto" to "تلقائي", "shown" to "ظاهر", "hidden" to "مخفي"), set.openShown, flat = true) { set.openShown = it }
                    }
                    HairLine()
                    Column(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp)) {
                        Text("خط الأدعية والزيارات", color = Theme.ink, fontSize = 15.sp)
                        Segments(listOf("amiri" to "أميري", "scheherazade" to "شهرزاد"), set.textFont, flat = true) { set.textFont = it; Theme.textFont = it }
                    }
                    HairLine()
                    val app = LocalContext.current
                    var onMobile by remember { mutableStateOf(MushafFonts.onMobile(app)) }
                    ToggleRow("تنزيل المصحف على بيانات الجوال", "نحو ٩٠ ميغابايت مرة واحدة. إذا أُطفئ نزلت على الواي فاي فقط", onMobile) { onMobile = it; MushafFonts.onMobile(app, it) }
                    HairLine()
                    ToggleRow("نغمة البداية", "نغمة خفيفة عند بدء الاستماع. لا تُسمع إذا كان الجهاز صامتاً", set.tone) { set.tone = it }
                    HairLine()
                    ToggleRow("اهتزاز عند الخطأ", "يهتز الجهاز عندما تخطئ في كلمة", set.haptics) { set.haptics = it }
                    HairLine()
                    ToggleRow("صوت عند الخطأ", "نغمة قصيرة عندما تخطئ في كلمة. لا تُسمع إذا كان الجهاز صامتاً", set.errorTone) { set.errorTone = it }
                    if (!model.speech.cantKeep) {
                        HairLine()
                        ToggleRow("تسجيل قراءتك للمراجعة", "يبقى التسجيل في جهازك، ويُمسح عند بدء تسميع جديد", set.keepVoice) { set.keepVoice = it }
                        if (model.contribute.offered) {
                            HairLine()
                            ToggleRow("ساهم بتسجيلاتك", "يُرسَل صوت تسميعك مع النص وما علّمه التطبيق فيه، بلا اسمك ولا حسابك، ليُدرَّب عليه محرّك يفهم أصوات عامة القرّاء. لا يُرسَل شيء ما لم تفعّل هذا الخيار، ولك أن توقفه متى شئت", set.contribute) { set.contribute = it }
                            HairLine()
                            Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { removing = true }
                                .padding(horizontal = 16.dp, vertical = 8.dp).heightIn(min = 54.dp), verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    Text("احذف ما ساهمتُ به", fontSize = 15.sp)
                                    Text(when (removed) { true -> "حُذف ✓"; false -> "تعذّر الحذف، حاول عند توفّر الاتصال"; null -> "يحذف كل ما أُرسل من هذا الجهاز" },
                                        color = Theme.sub, fontSize = 12.5.sp, lineHeight = 18.sp)
                                }
                            }
                        }
                    }
                }
            }
            Section("الإشعارات والمناسبات") {
                val context = LocalContext.current
                var refused by remember { mutableStateOf(set.notifyOn && !Reminders.allowed(context)) }
                val turnOn = rememberNoticesSwitch(model) { refused = !it }
                var timing by remember { mutableStateOf(false) }
                Card {
                    ToggleRow("الإشعارات", if (refused) "غير مسموحة لهذا التطبيق. اسمح بها من إعدادات الجهاز ثم شغّلها هنا" else "يذكّرك التطبيق من الجهاز نفسه، دون إنترنت", set.notifyOn && !refused) {
                        if (it) turnOn() else { set.notifyOn = false; refused = false }
                    }
                    if (set.notifyOn && !refused) {
                        HairLine()
                        ToggleRow("مناسبات أهل البيت عليهم السلام", "صباح يوم المناسبة", set.notifyOccasions) { set.notifyOccasions = it }
                        HairLine()
                        ToggleRow("ليالي الأعمال", "عصر اليوم الذي قبل الليلة", set.notifyAmal) { set.notifyAmal = it }
                        HairLine()
                        ToggleRow("دعاء اليوم", "تذكير يومي في الوقت الذي تختاره", set.notifyDaily) { set.notifyDaily = it }
                        if (set.notifyDaily) {
                            HairLine()
                            Row(Modifier.fillMaxWidth().clickable { timing = true }.padding(horizontal = 16.dp).heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text("وقت التذكير", Modifier.weight(1f), fontSize = 15.sp)
                                val t = set.notifyDailyTime
                                Text("${arNum((t / 60 + 11) % 12 + 1)}:${arNum(t % 60).padStart(2, '٠')} ${if (t < 720) "ص" else "م"}", color = Theme.teal, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }
                    }
                }
                if (set.notifyOn && !refused) Card { ToggleRow("تذكيرات أخرى", "الأدعية والزيارات والسور في أوقاتها", set.notifyExtra) { set.notifyExtra = it } }
                Card { ToggleRow("مظاهر المناسبات", "بطاقة في الصفحة الرئيسية يوم المناسبة، ومظهر داكن في أيام الحزن", set.occasionThemes) { set.occasionThemes = it } }
                if (timing) TimeDialog(set.notifyDailyTime, onPick = { set.notifyDailyTime = it }) { timing = false }
            }
            Section("التاريخ الهجري") {
                val h = Amal.hijri(java.time.LocalDate.now(), model.hijriOffset)
                Text("اليوم ${h.text} ${arNum(h.y)}. «تلقائي» يتبع رؤية الهلال كما تُضبط في التطبيق كل شهر، والباقي بتقويم أم القرى",
                    color = Theme.sub, fontSize = 12.5.sp)
                Segments(listOf("auto" to "تلقائي", "-1" to "يوم قبله", "0" to "أم القرى", "1" to "يوم بعده"), set.hijriMode) { set.hijriMode = it }
            }
            Section("متقدم") {
                Card {
                    ToggleRow("محرك «تلاوة» للقرآن الكريم", "يتعرّف على تلاوتك على الجهاز، من دون إنترنت. من مشروع Tilawa ‏(tilawa.dev)" + slow(model.tilawa), set.tilawa) { set.tilawa = it }
                    HairLine()
                    if (model.sounds.shipped) {
                        ToggleRow("رأي ثانٍ في القرآن الكريم", "يستمع محرك «الأصوات» مع «تلاوة»، فإن سمع كلمةً غير كلمة النص أعادك إليها. يعمل على الأجهزة السريعة", set.second, enabled = set.tilawa) { set.second = it }
                        HairLine()
                        Column(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp)) {
                            Text("محرك الأدعية والزيارات", color = Theme.ink, fontSize = 15.sp)
                            Text((if (set.sounds) "يسمع الحروف كما نُطقت، فيعرف الكلمة إذا قيلت مكانها كلمةٌ أخرى. على الجهاز، من دون إنترنت. النموذج: zipformer_p-arabic-v2 من Muno459، للتطبيقات المجانية فقط" else "محرك التعرّف في الجهاز نفسه، وقد يحتاج إلى الإنترنت") + (if (set.sounds) slow(model.sounds) else ""), color = Theme.sub, fontSize = 12.sp)
                            Segments(listOf(true to "الأصوات", false to "قوقل"), set.sounds, flat = true) { set.sounds = it }
                        }
                        HairLine()
                    }
                    ToggleRow("تزويد قوقل بالنص المتوقع", "يساعد في التعرّف على الكلمات النادرة", set.useHints) { set.useHints = it }
                    HairLine()
                    ToggleRow("تعرّف قوقل من دون إنترنت", "إذا كانت العربية محمّلة على الجهاز، ودقته أقل غالباً", set.offline) { set.offline = it }
                    HairLine()
                    ToggleRow("تجاوز الكلمات غير المسموعة تلقائياً", null, set.autoSkip, enabled = !set.strict) { set.autoSkip = it }
                    HairLine()
                    ToggleRow("التسميع الدقيق", "لا يتجاوز كلمة تركتها أو قرأتها خطأ، ويتوقف عندها حتى تقرأها أو تكشفها. يتسامح فقط مع أخطاء السماع", set.strict) { set.strict = it }
                    HairLine()
                    Row(Modifier.fillMaxWidth().clickable(enabled = learned > 0) { forgetting = true }
                        .padding(horizontal = 16.dp, vertical = 8.dp).heightIn(min = 54.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text("ما تعلّمه التطبيق من صوتك", fontSize = 15.sp)
                            Text(if (learned == 0) "حين تضغط «قرأتها صحيحة» على كلمة، يتذكر ما سمعه منك فلا يعدّه خطأً مرة أخرى"
                                 else "${arNum(learned)} كلمة. اضغط لينساها", color = Theme.sub, fontSize = 12.5.sp, lineHeight = 18.sp)
                        }
                    }
                    HairLine()
                    val log = model.live.now.log
                    Row(Modifier.fillMaxWidth().clickable { clipboard.setText(AnnotatedString(log.joinToString("\n"))); copied = true }
                        .padding(horizontal = 16.dp).heightIn(min = 54.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(if (copied) "نُسخ السجل ✓" else "نسخ سجل الجلسة", Modifier.weight(1f), fontSize = 15.sp)
                        Text("${arNum(log.size)} حدث", color = Theme.sub, fontSize = 12.5.sp)
                    }
                }
            }
            if (!model.off("reports")) Section("تواصل معنا") {
                Card {
                    LinkRow("اقتراح أو مشكلة أو شكوى", Theme.ink) { suggesting = true }
                    if (model.outbox.items.isNotEmpty()) {
                        HairLine()
                        LinkRow(if (model.outbox.sending) "جارٍ إرسال ملاحظاتك…" else "ملاحظات لم تُرسل (${arNum(model.outbox.items.size)}). أعد المحاولة", Theme.teal) { model.outbox.flush() }
                        HairLine()
                        LinkRow("مسح الملاحظات التي لم تُرسل", Theme.red) { clearing = true }
                    }
                }
                Text("إذا وجدت مشكلة في كلمة، فاضغط عليها مطوّلاً أثناء القراءة واختر «إبلاغ عن الكلمة».", color = Theme.sub, fontSize = 12.5.sp, lineHeight = 18.sp)
            }
            Card { LinkRow("إعادة الجولة التعريفية", Theme.teal) { set.tourHomeDone = false; set.tourReadingDone = false; model.close() } }
            Section("مساعدة") {
                Card {
                    Help("كيف أبدأ التسميع؟", "اختر نصاً، ثم اضغط الميكروفون واقرأ من حفظك. تظهر كل كلمة تنطقها صحيحة. وإذا نسيت كلمة فاضغط «تلميح» ليظهر أول حرف منها، أو «اكشف الكلمة».")
                    HairLine()
                    Help("ما معنى الألوان؟", "لون الكتابة العادي: قراءة صحيحة. الأحمر: خطأ. البرتقالي: كلمة لم يسمعها التطبيق فتجاوزها. الرمادي: نص اختياري بين [ ]. الأصفر: كلمات أخطأت فيها من قبل.")
                    HairLine()
                    Help("كيف أستخدم المفضلة؟", "اضغط النجمة بجانب النص ليُضاف إلى المفضلة، ثم اضغط «المفضلة» أعلى القائمة لتجد نصوصك بالترتيب الذي أضفتها به. واضغط النجمة مرة أخرى لإزالته منها.")
                    HairLine()
                    Help("كيف أحفظ الروايات؟", "اضغط «الروايات» أسفل الشاشة، واختر رواية واقرأها حتى تحفظها، ثم افتحها وسمّعها. إذا أكملتها من حفظك دون أن تكشف منها كلمة حُسبت في عدد ما حفظته.")
                    HairLine()
                    Help("ما هي خطة الأربعين؟", "أربعون رواية تختارها من كل الأقسام، أو من أقسام تحددها، أو واحدة واحدة. يعرض لك التطبيق التالية منها، ويعود إليك ما حفظته للمراجعة بعد يوم، ثم ٣ أيام، ثم أسبوع، ثم كل شهر. وإذا أخطأت في المراجعة عادت إليك الرواية في اليوم التالي.")
                    HairLine()
                    Help("كيف أختبر نفسي في الروايات؟", "افتح «الروايات» ثم اضغط «اختبرني». تكون الأسئلة مما حفظته فقط: تكمل الرواية، أو تسمّعها من موضوعها، أو تختار قائلها.")
                    HairLine()
                    Help("كيف أقرأ والنص ظاهر؟", "اضغط «إظهار الكل» ثم الميكروفون. يظهر النص كله، وتُظلَّل الكلمة التي وصلت إليها وتتقدّم معك.")
                    HairLine()
                    Help("لماذا تظهر بعض الكلمات بالبرتقالي؟", "ربما نطقتها صحيحة ولم يتعرّف عليها الجهاز، خصوصاً الكلمات النادرة. راجعها في «مراجعة القراءة» وتأكد منها.")
                    HairLine()
                    if (!model.speech.cantKeep) {
                        Help("كيف أسمع قراءتي؟", "بعد التسميع افتح «مراجعة القراءة»، واضغط زر التشغيل عند الكلمة لتسمع ما قلته. إن كانت قراءتك صحيحة فاضغط «قرأتها صحيحة» ليُحذف الخطأ من نتيجتك، ويتذكر التطبيق ما سمعه منك فلا يعدّه خطأً مرة أخرى.")
                        HairLine()
                    }
                    Help("ما هو «التسميع الدقيق»؟", "خيار في «متقدم». إذا شغّلته توقف التطبيق عند كل كلمة لم يسمعها صحيحة، ولم يتجاوزها حتى تعيدها أو تضغط «اكشف الكلمة». وقد يطلب منك إعادة كلمة قرأتها صحيحة إذا لم يتعرّف عليها الجهاز.")
                    HairLine()
                    Help("ما هو «اختبرني»؟", "تظهر لك بداية مقطع من موضع عشوائي، وتكمله أنت من حفظك. كل كلمة تكشفها تُحسب خطأً، وفي النهاية ترى نتيجتك وتعيد الأسئلة التي أخطأت فيها.")
                    HairLine()
                    Help("النطاق والمراجعة", "من «النطاق» يمكنك تسميع مقاطع محددة فقط. وبعد الانتهاء، يعيد لك «راجع الأخطاء» المقاطع التي أخطأت فيها.")
                }
            }
            Card {
                LinkRow("المصادر", Theme.ink, onSources)
                HairLine()
                val context = LocalContext.current
                LinkRow("سياسة الخصوصية", Theme.ink) { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://ahmadalatiyah-ai.github.io/tasmee3/privacy/"))) } }
            }
        }
    }
}

/** «وقت التذكير»: the phone's own clock, in the app's colours. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TimeDialog(minutes: Int, onPick: (Int) -> Unit, onDismiss: () -> Unit) {
    val state = rememberTimePickerState(minutes / 60, minutes % 60, android.text.format.DateFormat.is24HourFormat(LocalContext.current))
    MaterialTheme(if (Theme.light) lightColorScheme(primary = Theme.teal) else darkColorScheme(primary = Theme.teal)) {
        AlertDialog(
            onDismissRequest = onDismiss,
            containerColor = Theme.sheet, titleContentColor = Theme.ink,
            title = { Text("وقت التذكير", fontSize = 18.sp, fontWeight = FontWeight.Bold) },
            text = { TimePicker(state) },
            confirmButton = { TextButton({ onPick(state.hour * 60 + state.minute); onDismiss() }) { Text("تم", color = Theme.teal, fontWeight = FontWeight.Bold) } },
            dismissButton = { TextButton(onDismiss) { Text("إلغاء", color = Theme.soft) } },
        )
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

/** Said of an engine this phone can't run. */
private fun slow(e: Ear) = if (e.state == Ear.State.FAILED) "\nتعذّر تشغيله على هذا الجهاز، فيسمعك محرك قوقل بدلاً منه" else ""

@Composable
private fun ToggleRow(title: String, sub: String?, on: Boolean, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.4f).toggleable(on, enabled, Role.Switch, onChange).padding(horizontal = 16.dp, vertical = 8.dp).heightIn(min = 44.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 15.sp)
            if (sub != null) Text(sub, color = Theme.sub, fontSize = 12.sp, lineHeight = 17.sp)
        }
        Toggle(on, onChange = null)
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
