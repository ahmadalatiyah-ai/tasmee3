package com.ahmad.tasmee3

import android.app.Activity
import android.content.Context
import android.content.SharedPreferences
import android.util.Base64
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.credentials.CredentialManager
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import com.ahmad.tasmee3.core.TextItem
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import kotlin.math.abs

/** The phone's side of the account: what there is to keep, and how to change it. */
interface Kept {
    fun marks(): Map<String, Mark>
    val lastTitle: String?
    var texts: List<TextItem>
    var favs: List<String>
    var recall: Map<String, Recall>
    var plan: HadithPlan?
    /** Deleted on another phone: kept in this one's bin too. */
    fun toBin(items: List<TextItem>)
    /** The deleted texts still on the phone go. */
    fun emptyBin()
    fun put(marks: Map<String, Mark>, last: String?)
    fun remove(titles: Set<String>, last: Boolean)
    /** Something came from the account. */
    fun arrived()
}

/** Already worded for the reader. */
class Problem(val text: String) : Exception(text)

/**
 * Signing in, which is optional, and keeping the account's documents in step with the phone.
 * Firebase Authentication over plain HTTPS. The same as ios/Tasmee3/Account.swift.
 * Everything here runs on the main thread except the requests themselves.
 */
class Account(context: Context, private val scope: CoroutineScope, private val kept: Kept) {
    private class Code(val code: String) : Exception(code)

    // Left out of backups (res/xml/backup.xml, extraction.xml): it lets its holder in.
    private val d: SharedPreferences = context.getSharedPreferences("account", Context.MODE_PRIVATE)
    private val file = File(context.filesDir, "sync.json")

    var email by mutableStateOf(d.getString("email", null))
        private set
    var syncing by mutableStateOf(false)
        private set
    var syncFailed by mutableStateOf(false)
        private set

    private val uid get() = d.getString("uid", null)
    private var token = ""
    private var tokenEnds = 0L
    private var again = false
    private var job: Job? = null

    // region signing in

    suspend fun signIn(email: String, password: String) = enter("accounts:signInWithPassword", JSONObject().put("email", email).put("password", password))

    suspend fun signUp(email: String, password: String) {
        enter("accounts:signUp", JSONObject().put("email", email).put("password", password))
        // Proves the address is theirs, and leaves a message they can find it by later.
        runCatching { ask("accounts:sendOobCode", JSONObject().put("requestType", "VERIFY_EMAIL").put("idToken", token)) }
    }

    suspend fun sendReset(email: String) { ask("accounts:sendOobCode", JSONObject().put("requestType", "PASSWORD_RESET").put("email", email)) }

    /** False when the reader closed Google's sheet. */
    suspend fun signInWithGoogle(activity: Activity): Boolean {
        val id = try {
            val request = GetCredentialRequest.Builder().addCredentialOption(GetSignInWithGoogleOption.Builder(WEB_CLIENT).build()).build()
            GoogleIdTokenCredential.createFrom(CredentialManager.create(activity).getCredential(activity, request).credential.data).idToken
        } catch (e: GetCredentialCancellationException) {
            return false
        } catch (e: GetCredentialException) {
            throw Problem("تعذّر الدخول بحساب Google على هذا الجهاز. حاول مرة أخرى، أو استخدم البريد الإلكتروني.")
        } catch (e: RuntimeException) {
            throw UNKNOWN
        }
        enter("accounts:signInWithIdp", JSONObject().put("postBody", "id_token=$id&providerId=google.com").put("requestUri", "http://localhost").put("returnIdpCredential", false))
        return true
    }

    private suspend fun enter(what: String, body: JSONObject) {
        val a = ask(what, body.put("returnSecureToken", true))
        hold(a.getString("idToken"), a.optLong("expiresIn", 3600))
        email = a.optString("email")
        d.edit().putString("uid", a.getString("localId")).putString("email", email).putString("refresh", a.getString("refreshToken")).apply()
        sync()
    }

    /** What is on the phone stays on it. */
    suspend fun signOut() {
        settle()
        leave()
    }

    /** Deletes the account and all it holds; what is on the phone stays on it. */
    suspend fun delete() {
        val u = uid ?: return
        val id = idToken()
        // Firebase deletes an account only shortly after signing in: checked before anything goes.
        if (System.currentTimeMillis() / 1000 - signedInAt(id) >= 240) throw Problem("لحماية حسابك، سجّل الخروج ثم ادخل من جديد، وبعدها احذف الحساب مباشرةً.")
        settle()
        for (path in listOf("users/$u/data/progress", "users/$u/data/texts", "accounts/$u"))
            if (withContext(Dispatchers.IO) { Cloud.send("DELETE", path, token = id) }?.first != 200) throw OFFLINE
        ask("accounts:delete", JSONObject().put("idToken", id))
        leave()
        file.delete()
    }

    private fun leave() {
        token = ""; tokenEnds = 0; syncFailed = false; email = null
        d.edit().clear().apply()
    }

    private fun hold(id: String, seconds: Long) {
        token = id
        tokenEnds = System.currentTimeMillis() + (seconds - 120) * 1000
    }

    private suspend fun idToken(): String {
        if (System.currentTimeMillis() < tokenEnds) return token
        val refresh = d.getString("refresh", null) ?: throw UNKNOWN
        try {
            val a = post("securetoken.googleapis.com/v1/token", JSONObject().put("grant_type", "refresh_token").put("refresh_token", refresh))
            hold(a.getString("id_token"), a.optLong("expires_in", 3600))
            if (a.optString("refresh_token").isNotEmpty()) d.edit().putString("refresh", a.getString("refresh_token")).apply()
            return token
        } catch (c: Code) {
            // The account was deleted or its password changed elsewhere.
            // A deleted account shared nothing any more: what is here stays, whoever signs in next.
            if (c.code == "USER_NOT_FOUND") file.delete()
            if (c.code in setOf("TOKEN_EXPIRED", "USER_NOT_FOUND", "USER_DISABLED", "INVALID_REFRESH_TOKEN")) leave()
            throw problem(c.code)
        }
    }

    private fun signedInAt(jwt: String): Long = runCatching {
        JSONObject(String(Base64.decode(jwt.split('.')[1], Base64.URL_SAFE or Base64.NO_PADDING))).getLong("auth_time")
    }.getOrDefault(0)

    // endregion

    // region asking Firebase

    private suspend fun ask(what: String, body: JSONObject) =
        try { post("identitytoolkit.googleapis.com/v1/$what", body) } catch (c: Code) { throw problem(c.code) }

    private suspend fun post(path: String, body: JSONObject): JSONObject {
        val (code, text) = withContext(Dispatchers.IO) { Cloud.auth(path, body.toString()) } ?: throw OFFLINE
        val o = runCatching { JSONObject(text) }.getOrDefault(JSONObject())
        if (code != 200) throw Code(o.optJSONObject("error")?.optString("message").orEmpty().substringBefore(' '))
        return o
    }

    private fun problem(code: String) = when (code) {
        "EMAIL_EXISTS" -> Problem("يوجد حساب بهذا البريد. اختر «تسجيل الدخول».")
        "INVALID_LOGIN_CREDENTIALS", "INVALID_PASSWORD", "EMAIL_NOT_FOUND" ->
            Problem("البريد أو كلمة المرور غير صحيحة. وإن كنت قد سجّلت بحساب Google فاستخدم زر Google.")
        "INVALID_EMAIL", "MISSING_EMAIL" -> Problem("تأكد من كتابة البريد الإلكتروني.")
        "WEAK_PASSWORD" -> Problem("اختر كلمة مرور من ٨ أحرف على الأقل.")
        "TOO_MANY_ATTEMPTS_TRY_LATER" -> Problem("محاولات كثيرة. انتظر قليلاً ثم حاول مرة أخرى.")
        "USER_DISABLED" -> Problem("هذا الحساب موقوف.")
        "CREDENTIAL_TOO_OLD_LOGIN_AGAIN", "TOKEN_EXPIRED", "INVALID_ID_TOKEN", "USER_NOT_FOUND", "INVALID_REFRESH_TOKEN" ->
            Problem("انتهت مدة الدخول. سجّل الدخول من جديد.")
        else -> UNKNOWN
    }

    // endregion

    // region keeping in step

    /** What was last agreed with the account [uid]. */
    private class State(val uid: String, var progress: ProgressDoc? = null, var texts: TextsDoc? = null)

    private fun load(): State? = runCatching {
        val o = JSONObject(file.readText())
        State(o.getString("uid"), o.optJSONObject("progress")?.let { ProgressDoc.parse(it.toString()) }, o.optJSONObject("texts")?.let { TextsDoc.parse(it.toString()) })
    }.getOrNull()

    private fun save(s: State) {
        val o = JSONObject().put("uid", s.uid)
        s.progress?.let { o.put("progress", JSONObject(it.toJson())) }
        s.texts?.let { o.put("texts", JSONObject(it.toJson())) }
        val next = File(file.path + ".new")
        next.writeText(o.toString())
        next.renameTo(file)
    }

    /** Safe to call at any time; does nothing when signed out. */
    fun sync() {
        if (uid == null) return
        if (syncing) { again = true; return }
        syncing = true
        job = scope.launch {
            do {
                again = false
                syncFailed = !runCatching { run() }.getOrDefault(false)
            } while (again && uid != null)
            syncing = false
        }
    }

    /** Waits for what is left to send. */
    private suspend fun settle() {
        sync()
        job?.join()
    }

    private suspend fun run(): Boolean {
        val u = uid ?: return true
        load()?.takeIf { it.uid != u }?.let { removeFromPhone(it); file.delete(); kept.arrived() }
        val a = step(u, "progress", ProgressDoc(), ProgressDoc::parse, ProgressDoc::toJson, { it.progress }, { s, x -> s.progress = x },
            { known, now -> ProgressDoc.local(kept.marks(), kept.lastTitle, kept.favs, known, now, kept.recall, kept.plan) }, ProgressDoc::merged) { r ->
            kept.put(r.p, r.last?.title); kept.favs = r.favs(kept.favs); kept.recall = r.recall; kept.plan = r.plan
        }
        val b = step(u, "texts", TextsDoc(), TextsDoc::parse, TextsDoc::toJson, { it.texts }, { s, x -> s.texts = x },
            { known, now -> TextsDoc.local(kept.texts, known, now) }, TextsDoc::merged) { r ->
                r.gone(kept.texts).let { if (it.isNotEmpty()) kept.toBin(it) }
                kept.texts = r.items(kept.texts)
            }
        runCatching { tellSeen(u) }
        return a && b
    }

    /** Lets the control panel (admin/) list the accounts and when each was last used; at most every 6 hours. */
    private suspend fun tellSeen(u: String) {
        val now = System.currentTimeMillis()
        if (uid != u || abs(now - d.getLong("seen", 0)) <= 6 * 3_600_000L) return
        val id = idToken()
        val me = ask("accounts:lookup", JSONObject().put("idToken", id)).getJSONArray("users").getJSONObject(0)
        val p = me.optJSONArray("providerUserInfo")
        val by = List(p?.length() ?: 0) { p!!.getJSONObject(it).optString("providerId") }.sorted().joinToString(" ")
        val fields = mapOf("email" to me.getString("email"), "by" to by, "app" to "Android", "created" to me.getString("createdAt").toLong(), "seen" to now)
        if (withContext(Dispatchers.IO) { Cloud.put("accounts/$u", fields, id) } && uid == u) d.edit().putLong("seen", now).apply()
    }

    /**
     * The phone was another account's: what that account holds leaves the phone, and only
     * what was never shared with it stays.
     */
    private fun removeFromPhone(s: State) {
        s.progress?.let { known ->
            val now = ProgressDoc.local(kept.marks(), kept.lastTitle, kept.favs, known, Long.MAX_VALUE)
            kept.remove(now.p.filter { it.value.t != Long.MAX_VALUE }.keys, now.last?.t != Long.MAX_VALUE)
            kept.favs = kept.favs.filter { now.fav[it]?.t == Long.MAX_VALUE }
            kept.recall -= known.recall.keys
            if (known.plan != null) kept.plan = null
        }
        s.texts?.let { known ->
            val now = TextsDoc.local(kept.texts, known, Long.MAX_VALUE)
            kept.texts = kept.texts.filter { now.x[it.title]?.t == Long.MAX_VALUE }
            kept.emptyBin()
        }
    }

    private suspend fun <D> step(
        u: String, name: String, empty: D, parse: (String) -> D, json: (D) -> String, get: (State) -> D?, set: (State, D) -> Unit,
        local: (D?, Long) -> D, merged: (D, D, Long) -> D, apply: (D) -> Unit,
    ): Boolean {
        val path = "users/$u/data/$name"
        repeat(4) {
            val id = idToken()
            val (code, text) = withContext(Dispatchers.IO) { Cloud.send("GET", path, token = id) } ?: return false
            if (code != 200 && code != 404) return false
            var account = empty
            var version: String? = null
            if (code == 200) {
                // Unreadable (a later app's, say): this throws, and it is left alone rather than written over.
                val o = JSONObject(text)
                account = parse(o.getJSONObject("fields").getJSONObject("json").getString("stringValue"))
                version = o.getString("updateTime")
            }
            if (uid != u) return true
            val now = System.currentTimeMillis()
            val known = load()?.let(get)
            val mine = local(known, now)
            val both = merged(mine, account, now)
            if (both != account) {
                val c = withContext(Dispatchers.IO) { Cloud.write(path, json(both), version, id) } ?: return false
                // Another phone wrote in between: look again.
                if (c == 400 || c == 404 || c == 409 || c == 412) return@repeat
                if (c != 200 || uid != u) return false
            }
            // What changed here while it was being sent goes next time.
            var late = local(known, now)
            if (late != mine) {
                again = true
                if (known == null) return@repeat
                late = local(known, maxOf(System.currentTimeMillis(), now + 1))
            }
            val result = merged(late, both, System.currentTimeMillis())
            if (local(result, Long.MAX_VALUE) != result) { apply(result); kept.arrived() }
            save((load() ?: State(u)).also { set(it, both) })
            return true
        }
        return false
    }

    // endregion

    private companion object {
        /** Firebase's web client: the one Google's answer is meant for. */
        const val WEB_CLIENT = "733908844460-kdieapqt2ta3nqnf1ui1o1q7h21okk40.apps.googleusercontent.com"
        val OFFLINE = Problem("تعذّر الاتصال. تأكد من الإنترنت ثم حاول مرة أخرى.")
        val UNKNOWN = Problem("حدث خطأ. حاول مرة أخرى.")
    }
}
