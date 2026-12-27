package com.ahmad.tasmee3

import android.app.Activity
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** «الحساب»: sign in or make an account, and once in, what can be done with it. */
@Composable
fun AccountScreen(model: AppModel) {
    val account = model.account
    val scope = rememberCoroutineScope()
    val keyboard = LocalSoftwareKeyboardController.current
    val activity = LocalContext.current as? Activity
    var new by rememberSaveable { mutableStateOf(false) }
    var email by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    /** Written again for a new account: what is typed isn't seen. */
    var repeated by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf<String?>(null) }
    var deleting by remember { mutableStateOf(false) }

    fun run(what: suspend () -> Unit) {
        if (busy) return
        // The answer shows below the fields, where the keyboard would cover it.
        keyboard?.hide()
        problem = null; note = null; busy = true
        scope.launch {
            try { what() } catch (e: CancellationException) { throw e } catch (e: Exception) { problem = (e as? Problem)?.text ?: "حدث خطأ. حاول مرة أخرى." }
            busy = false
        }
    }

    fun enter() {
        run {
            val address = email.trim()
            if ('@' !in address) throw Problem("تأكد من كتابة البريد الإلكتروني.")
            if (password.isEmpty()) throw Problem("اكتب كلمة المرور.")
            if (new) {
                if (password.length < 8) throw Problem("اختر كلمة مرور من ٨ أحرف على الأقل.")
                if (password != repeated) throw Problem("كلمتا المرور غير متطابقتين. أعد كتابتهما.")
                account.signUp(address, password)
                note = "أُنشئ حسابك، وأرسلنا رسالة تأكيد إلى بريدك. قد تصل إلى البريد غير المرغوب فيه."
            } else account.signIn(address, password)
            password = ""; repeated = ""
        }
    }

    if (deleting) Confirm("هل تريد حذف حسابك؟", "حذف الحساب", "يُحذف الحساب وكل ما حُفظ فيه نهائياً، ويبقى ما على هذا الجهاز. للتأكيد، اكتب كلمة «حذف».", word = "حذف",
        onYes = { run { account.delete(); note = "حُذف الحساب." } }, onDismiss = { deleting = false })

    Column(Modifier.fillMaxSize().background(Theme.bg).readable().statusBarsPadding().navigationBarsPadding().imePadding()) {
        ScreenTitle("الحساب") { model.leaveAccount() }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(20.dp), Arrangement.spacedBy(16.dp)) {
            val signedIn = account.email
            if (signedIn != null) {
                Column(Modifier.fillMaxWidth().background(Theme.card, RoundedCornerShape(16.dp)).padding(16.dp), Arrangement.spacedBy(4.dp)) {
                    Plain(signedIn, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
                    Text(
                        if (account.syncing) "جارٍ الحفظ…" else if (account.syncFailed) "لم يُحفظ آخر ما قرأت. سيُعاد الحفظ عند توفّر الإنترنت." else "تقدّمك محفوظ في حسابك.",
                        color = if (account.syncFailed && !account.syncing) Theme.orange else Theme.sub, fontSize = 13.sp)
                }
                BigButton("حفظ الآن", Look.OUTLINE, Modifier.fillMaxWidth(), !busy) { account.sync() }
                BigButton("تسجيل الخروج", Look.OUTLINE, Modifier.fillMaxWidth(), !busy) { run { account.signOut() } }
                Text("عند تسجيل الخروج يبقى تقدّمك على هذا الجهاز.", color = Theme.sub, fontSize = 12.5.sp)
                Link("حذف الحساب", Theme.red) { if (!busy) deleting = true }
            } else {
                Text("الحساب اختياري. يحفظ تقدّمك ومفضلتك والكلمات التي أخطأت فيها والنصوص التي أضفتها، لتجدها على كل أجهزتك. ويرى مدير التطبيق بريدك وتاريخ آخر استخدام لك.",
                    color = Theme.soft, fontSize = 14.5.sp, lineHeight = 23.sp)
                BigButton("المتابعة بحساب Google", Look.FILLED, Modifier.fillMaxWidth(), !busy) { run { if (activity != null && account.signInWithGoogle(activity)) password = "" } }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    HairLine(Modifier.weight(1f))
                    Text("أو بالبريد الإلكتروني", color = Theme.sub, fontSize = 12.5.sp)
                    HairLine(Modifier.weight(1f))
                }
                Segments(listOf(false to "تسجيل الدخول", true to "حساب جديد"), new) { new = it; problem = null; note = null }
                Entry("البريد الإلكتروني", email, KeyboardType.Email) { email = it }
                Entry(if (new) "كلمة المرور (٨ أحرف على الأقل)" else "كلمة المرور", password, KeyboardType.Password, onGo = if (new) null else ::enter) { password = it }
                if (new) Entry("أعد كتابة كلمة المرور", repeated, KeyboardType.Password, onGo = ::enter) { repeated = it }
                BigButton(if (new) "إنشاء الحساب" else "دخول", Look.OUTLINE, Modifier.fillMaxWidth(), !busy) { enter() }
                if (!new) {
                    Link("نسيت كلمة المرور؟", Theme.teal) {
                        run {
                            if ('@' !in email) throw Problem("اكتب بريدك في الخانة أعلاه، ثم اضغط «نسيت كلمة المرور؟».")
                            account.sendReset(email.trim())
                            note = "إذا كان لهذا البريد حساب، فستصلك رسالة لاختيار كلمة مرور جديدة. قد تصل إلى البريد غير المرغوب فيه."
                        }
                    }
                    Text("نسيت أي بريد استخدمت؟ ابحث في صناديق بريدك عن رسالة من «تسميع»؛ فهي تصل إلى البريد الذي سجّلت به.",
                        color = Theme.sub, fontSize = 12.5.sp, lineHeight = 19.sp)
                }
            }
            problem?.let { Text(it, color = Theme.red, fontSize = 14.sp, lineHeight = 21.sp) }
            note?.let { Text(it, color = Theme.teal, fontSize = 14.sp, lineHeight = 21.sp) }
        }
    }
}

@Composable
fun Link(text: String, color: androidx.compose.ui.graphics.Color, onClick: () -> Unit) {
    Box(Modifier.clickable(onClick = onClick).heightIn(min = 44.dp), Alignment.CenterStart) { Text(text, color = color, fontSize = 15.sp, fontWeight = FontWeight.SemiBold) }
}

/** An address or a password: both are written from the left. */
@Composable
private fun Entry(label: String, value: String, type: KeyboardType, onGo: (() -> Unit)? = null, onChange: (String) -> Unit) {
    val shape = RoundedCornerShape(14.dp)
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(label, color = Theme.sub, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
            BasicTextField(value, onChange, Modifier.fillMaxWidth().background(Theme.card, shape).border(1.dp, Theme.line, shape).padding(14.dp).semantics { contentDescription = label },
                singleLine = true, textStyle = TextStyle(color = Theme.ink, fontSize = 16.sp), cursorBrush = SolidColor(Theme.teal),
                keyboardOptions = KeyboardOptions(keyboardType = type, autoCorrectEnabled = false, imeAction = if (onGo != null) ImeAction.Go else ImeAction.Next),
                keyboardActions = KeyboardActions(onGo = { onGo?.invoke() }),
                visualTransformation = if (type == KeyboardType.Password) PasswordVisualTransformation() else VisualTransformation.None)
        }
    }
}
