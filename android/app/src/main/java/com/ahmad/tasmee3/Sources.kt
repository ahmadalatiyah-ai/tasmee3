package com.ahmad.tasmee3

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

private val groups = listOf(
    "القرآن الكريم" to listOf("مصحف المدينة النبوية" to "مجمع الملك فهد لطباعة المصحف الشريف"),
    "الأدعية والزيارات والأعمال" to listOf("مفاتيح الجنان" to "الشيخ عباس القمي", "الصحيفة السجادية" to "الإمام زين العابدين عليه السلام", "مصباح المتهجد" to "الشيخ الطوسي", "المصباح، والبلد الأمين" to "الشيخ الكفعمي", "إقبال الأعمال، ومهج الدعوات، وجمال الأسبوع" to "السيد ابن طاووس", "بحار الأنوار" to "العلامة المجلسي"),
    "الخطب والروايات" to listOf("نهج البلاغة" to "جمع الشريف الرضي", "الكافي" to "الشيخ الكليني", "كامل الزيارات" to "الشيخ ابن قولويه", "ثواب الأعمال، ومن لا يحضره الفقيه، والأمالي" to "الشيخ الصدوق", "غرر الحكم" to "الآمدي"),
    "الرثاء والشعر" to listOf("ديوان السيد حيدر الحلي" to "تحقيق علي الخاقاني", "نيل الأماني" to "الشيخ حسن الدمستاني", "النصاريات الكبرى" to "الشيخ محمد نصار", "الجمرات الودية" to "الملا عطية الجمري"),
)

/** «المصادر»: the books the texts go back to, and thanks for the arrangement. The same list as SourcesView in ios/Tasmee3/SettingsView.swift. */
@Composable
fun Sources(onDismiss: () -> Unit) {
    BackHandler(onBack = onDismiss)
    Column(Modifier.fillMaxSize().background(Theme.bg).pointerInput(Unit) { detectTapGestures { } }.readable().statusBarsPadding().navigationBarsPadding()) {
        ScreenTitle("المصادر", onDismiss)
        Column(Modifier.verticalScroll(rememberScrollState()).padding(20.dp), Arrangement.spacedBy(18.dp)) {
            Text("الكتب التي ترجع إليها نصوص التطبيق.", color = Theme.sub, fontSize = 14.sp)
            for ((name, books) in groups) Section(name) {
                Column(Modifier.fillMaxWidth().background(Theme.card, RoundedCornerShape(16.dp))) {
                    books.forEachIndexed { i, (book, by) ->
                        Column(Modifier.padding(horizontal = 16.dp, vertical = 9.dp)) {
                            Text(book, color = Theme.ink, fontFamily = Theme.amiri, fontSize = 18.sp, lineHeight = 28.sp, fontWeight = FontWeight.Bold)
                            Text(by, color = Theme.sub, fontSize = 12.5.sp)
                        }
                        if (i < books.size - 1) HairLine()
                    }
                }
            }
            Section("شكر وتقدير") {
                Text("استعنّا ببرنامج «حقيبة المؤمن» في تقسيم الأدعية والزيارات وترتيبها، فلهم منا جزيل الشكر.", color = Theme.ink, fontSize = 15.sp, lineHeight = 25.sp,
                    modifier = Modifier.fillMaxWidth().background(Theme.tealBg, RoundedCornerShape(16.dp)).padding(16.dp))
            }
        }
    }
}
