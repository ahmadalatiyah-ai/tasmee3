package com.ahmad.tasmee3

import android.app.Application
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.Amal
import com.ahmad.tasmee3.core.Config
import com.ahmad.tasmee3.core.Session
import com.ahmad.tasmee3.core.Sections
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.arNum
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

const val ALL = "الكل"
const val MINE = "نصوصي"
const val QURAN = "القرآن الكريم"
const val FAVS = "المفضلة"

/** A session the screens can watch: reading [now] in a composable redraws it after every change. */
class LiveSession {
    private val s = Session()
    private var tick by mutableIntStateOf(0)

    /** The session as it is now; the calling composable is redrawn when it changes. */
    val now: Session get() { tick; return s }

    fun act(block: Session.() -> Unit) {
        s.block()
        tick += 1
    }
}

/** What the recogniser hears for this reader's words (Session.HeardMemory), kept between runs. */
private fun loadHeard(app: Application) {
    val p = app.getSharedPreferences("heard", Application.MODE_PRIVATE)
    Session.HeardMemory.map.clear()
    for ((w, v) in p.all) (v as? Set<*>)?.let { s -> Session.HeardMemory.map[w] = s.mapNotNull { it as? String }.toMutableSet() }
    Session.HeardMemory.changed = {
        p.edit().clear().apply { Session.HeardMemory.map.forEach { (w, s) -> putStringSet(w, s.toSet()) } }.apply()
    }
}

enum class Screen { HOME, READING, RESULT, SETTINGS, ADD, QUIZ, ACCOUNT }

class AppModel(app: Application) : AndroidViewModel(app) {
    private val renames = Renames(app).also { it.migrate(app.getSharedPreferences("progress", Application.MODE_PRIVATE)) }
    val progress = Progress(app)
    val outbox = Outbox(app, viewModelScope)
    /** The opening plays once, when the app starts. */
    var opening by mutableStateOf(true)
    val settings = Settings(app)
    val speech = SpeechEngine(app)
    val live = LiveSession()
    /** The engines that hear the reader on the phone itself: du'a and ziyarat, and the Qur'an. */
    val sounds = SoundsEar(app)
    val tilawa = TilawaEar(app, viewModelScope, sounds)
    /** The reading, kept so the reader can hear it; a test is not. */
    val voice = Voice(app)
    /** The recording the microphone is writing to now. */
    @Volatile private var recorder: Voice? = null
    private val store = UserTexts(app, renames)
    private val catalog = Catalog(app)
    val account = Account(app, viewModelScope, object : Kept {
        override fun marks() = progress.marks()
        override val lastTitle get() = progress.last
        override var texts
            get() = store.load()
            set(items) = store.save(items)
        override fun toBin(items: List<TextItem>) { bin = items.map { System.currentTimeMillis() to it } + store.bin(); store.saveBin(bin) }
        override fun emptyBin() { store.saveBin(emptyList()); bin = emptyList() }
        override var favs by progress::favs
        override var recall
            get() = progress.hadith.recall
            set(v) { progress.hadith.recall = v }
        override var plan
            get() = progress.hadith.plan
            set(v) { progress.hadith.plan = v }
        override fun put(marks: Map<String, Mark>, last: String?) = progress.put(marks, last)
        override fun remove(titles: Set<String>, last: Boolean) = progress.remove(titles, last)
        override fun arrived() {
            // Your own texts at once, so adding one now can't undo what came.
            userTexts = store.load()
            viewModelScope.launch { count(userTexts) }
            newList = true
            showNewList()
        }
    })
    /** A newer list was downloaded while reading; it shows once the reader is back. */
    private var newList = false

    private var bundled by mutableStateOf(emptyList<TextItem>())
    var userTexts by mutableStateOf(emptyList<TextItem>())
        private set
    /** The list: the reader's own texts first, then the app's (one of yours hides one of the same name). */
    val texts: List<TextItem> get() { val mine = userTexts.map { it.title }.toSet(); return userTexts + bundled.filter { it.title !in mine } }
    val wordCounts = mutableStateMapOf<String, Int>()

    // Kept here so the list is as it was left after a reading.
    var query by mutableStateOf("")
    var cat by mutableStateOf(ALL)
    /** The sub-section chosen under a section; null is «الكل». */
    var sub by mutableStateOf<String?>(null)
    /** The a'mal of the Hijri months (amal.json). */
    private val shippedAmal = Amal.parse(runCatching { app.assets.open("amal.json").bufferedReader().use { it.readText() } }.getOrDefault("{}"))
    private var amalFor: Pair<Config?, List<com.ahmad.tasmee3.core.AmalItem>>? = null
    /** With the panel's changes; worked out again only when the config changes. */
    val amal: List<com.ahmad.tasmee3.core.AmalItem> get() {
        val c = config
        amalFor?.takeIf { it.first === c }?.let { return it.second }
        return Amal.merged(shippedAmal, c?.amalOff.orEmpty(), c?.amalSet.orEmpty()).also { amalFor = c to it }
    }
    private val allSections = Sections.parse(runCatching { app.assets.open("sections.json").bufferedReader().use { it.readText() } }.getOrDefault("{}"))
    /** The sections of the texts there are: sections.json, then any other category. */
    val sections get() = Sections.arrange(bundled.filter { b -> userTexts.none { it.title == b.title } }, config?.sections?.let { Sections.merged(it, allSections) } ?: allSections)

    private val prefs = app.getSharedPreferences("config", Application.MODE_PRIVATE)
    /** What the control panel set (published/config), kept on the phone. */
    var config by mutableStateOf(Config.parse(prefs.getString("json", null)).also { words = it?.words.orEmpty(); Theme.colors = it?.colors.orEmpty() })
        private set
    /** Days from Umm al-Qura: the control panel's, unless the reader chose otherwise in the settings. */
    init { settings.panel = config?.defaults ?: Config.Defaults() }
    /** True once, ever: after the first text is finished, for someone not signed in. */
    fun offerSignIn() = !off("accounts") && account.email == null && !prefs.getBoolean("signInOffered", false)
    /** Called once the card is on screen, so a recreated screen has already counted it. */
    fun offered() = prefs.edit().putBoolean("signInOffered", true).apply()

    fun off(feature: String) = config?.off?.contains(feature) == true
    private val version = runCatching { app.packageManager.getPackageInfo(app.packageName, 0).versionName }.getOrNull().orEmpty()
    /** «ساهم بتسجيلاتك». */
    val contribute = Contribute(app, viewModelScope, settings, version) { off("contribute") }
    /** The panel asks for a newer version than this one. */
    val outdated get() = config?.minVersion?.let { Config.older(version, it) } == true
    val hijriOffset get() = settings.hijriOffset(config)
    private val shippedOccasions = Reminders.shipped(app)
    val occasions get() = config?.occasions ?: shippedOccasions
    /** Looked at again each time the app comes back, so the day's card and look follow the date. */
    var today by mutableStateOf(java.time.LocalDate.now())
    /** Where the Qur'an's words sit in the mushaf, read when its pages are first asked for. */
    val mushaf by lazy { Texts.mushaf(app) }
    val zones = runCatching { org.json.JSONObject(app.assets.open("zones.json").bufferedReader().use { it.readText() }) }.getOrNull().also { com.ahmad.tasmee3.core.Sun.zones = it }
    /** The day whose occasion shows: it runs from maghrib of the eve to maghrib of the day. The date shown is not moved. */
    var occasionDay by mutableStateOf(com.ahmad.tasmee3.core.Sun.occasionDay(java.time.ZonedDateTime.now(), zones))
        private set
    fun lookAtDay() {
        // A change the panel scheduled has come due since the config was read.
        if (System.currentTimeMillis() >= (config?.next ?: Long.MAX_VALUE)) Config.parse(prefs.getString("json", null))?.let { new ->
            config = new
            words = new.words
            Theme.colors = new.colors
            settings.panel = new.defaults
            hadiths = hadiths.moved(new.doors?.moved.orEmpty())
            notice = new.noticeNow(closed = prefs.getString("closed", null))
        }
        today = java.time.LocalDate.now(); occasionDay = com.ahmad.tasmee3.core.Sun.occasionDay(java.time.ZonedDateTime.now(), zones) }
    /** The day of joy or sorrow it is; only the panel can switch them off. */
    val occasionToday get() = if (off("occasions")) null else Amal.hijri(occasionDay, hijriOffset).let { h -> occasions.firstOrNull { it.kind != "amal" && it.m == h.m && it.d == h.d } }
    /** Where the controls the tour points at are on the screen. */
    val tourBounds = mutableStateMapOf<String, androidx.compose.ui.geometry.Rect>()
    /** Sets the notices again: after the settings, the dates or the list of occasions change. */
    fun remind() { viewModelScope.launch(Dispatchers.IO) { Reminders.schedule(getApplication()) } }
    var notice by mutableStateOf(config?.noticeNow(closed = prefs.getString("closed", null)))
        private set
    fun closeNotice() { notice?.let { prefs.edit().putString("closed", it.text).apply() }; notice = null }
    private val ui = app.getSharedPreferences("ui", Application.MODE_PRIVATE)
    /** Under «القرآن الكريم»: the ajza' rather than the surahs. */
    var quranByJuz by mutableStateOf(ui.getBoolean("quranByJuz", false))
        private set
    fun byJuz(on: Boolean) {
        if (on != quranByJuz) homeList.requestScrollToItem(0)
        quranByJuz = on
        ui.edit().putBoolean("quranByJuz", on).apply()
    }
    val homeList = LazyListState()

    /** The narrations, beside the texts on the first screen. */
    private val shippedDoors = com.ahmad.tasmee3.core.Doors.groups(org.json.JSONObject(app.assets.open("hadithGroups.json").bufferedReader().use { it.readText() }).optJSONArray("groups")).orEmpty()
    /** The narrations' doors in groups: the panel's, or the app's own. */
    val doorGroups get() = config?.doors?.groups ?: shippedDoors
    var hadiths by mutableStateOf(Hadiths.load(app).moved(config?.doors?.moved.orEmpty()))
        private set
    var inHadith by mutableStateOf(false)
    val hadithList = LazyListState()
    var hadithQuery by mutableStateOf("")
    var hadithCat by mutableStateOf(ALL)
    val known get() = hadiths.all.filter { progress.done(it.title) }
    /** The narration being recited, when it is one. */
    var hadith by mutableStateOf<Hadith?>(null)
        private set

    var current by mutableStateOf<TextItem?>(null)
        private set
    private var reading by mutableStateOf(false)
    private var over by mutableStateOf<Screen?>(null)
    val screen get() = over ?: if (reading) Screen.READING else Screen.HOME

    var hint by mutableStateOf(false)
    private var peekNow by mutableStateOf(false)
    /** The whole text shows, to read along with. The reading is still checked as set in Settings:
     *  showing the text used to let the app pass whole lines left out (the user, 17 Dec 2026). */
    var peek
        get() = peekNow
        set(on) { peekNow = on }
    /** Segments being read for a range or a review; null = the whole text. */
    var segs by mutableStateOf<Set<Int>?>(null)
        private set
    var scopeLabel by mutableStateOf<String?>(null)
        private set
    var range by mutableStateOf<IntRange?>(null)
        private set

    var quiz by mutableStateOf<QuizModel?>(null)
        private set

    init {
        Theme.loadFonts(app.assets)
        loadHeard(app)
        viewModelScope.launch {
            val (mine, all) = withContext(Dispatchers.IO) { store.load() to catalog.load() }
            userTexts = mine
            show(all)
            count(mine)
        }
        speech.onTaskStart = { quiz?.taskStarted() ?: live.act { taskStarted() } }
        speech.onWords = { words, final -> quiz?.heard(words, final) ?: heard(words, final) }
        speech.keep = { settings.keepVoice || contribute.wanted }
        // A test keeps its own recording for each question (QuizModel.voice).
        speech.onOpen = {
            recorder = quiz?.let { it.voice } ?: voice.takeIf { settings.keepVoice }
            recorder?.begin(quiz?.live?.now ?: live.now)
            // Only a recital is contributed, not a test.
            if (quiz == null) contribute.begin(live.now, current, when (speech.ear?.invoke()?.takeIf { it.state == Ear.State.READY }) { tilawa -> "tilawa"; sounds -> "sounds"; else -> "google" })
        }
        speech.onAudio = { b, n -> recorder?.add(b, n); contribute.add(b, n) }
        speech.onClose = { recorder?.note(quiz?.live?.now ?: live.now); recorder?.end(); recorder = null; contribute.end(live.now) }
        // A test is heard by the phone's recogniser, as on iOS.
        speech.ear = { if (quiz != null) null else current?.let { t -> if (t.marks != null) tilawa.takeIf { settings.tilawa && it.refs(t) != null } else sounds.takeIf { settings.sounds } } }
        speech.onEar = { e -> current?.let { e.start(live, it, ::heard) { live.act { taskStarted() } } } }
        live.now.onReset = { voice.clear() }
        speech.hints = { hintStrings((quiz?.live ?: live).now) }
        applySettings()
    }

    private suspend fun show(all: List<Catalog.Entry>) {
        val mine = userTexts.map { it.title }.toSet()
        renames.carry(getApplication<Application>().getSharedPreferences("progress", Application.MODE_PRIVATE),
            all.flatMap { e -> e.old.filter { it !in mine }.map { it to e.text.title } })
        bundled = all.map { it.text }
        tilawa.surahs = bundled.filter { it.cat == QURAN && it.part == 0 }.map { it.title }
        follow()
        if (cat != ALL && cat != MINE && cat != FAVS && sections.none { it.name == cat }) cat = ALL
        count(bundled)
    }

    /** Looks for texts newly published from the control panel. */
    fun checkCatalog() {
        viewModelScope.launch {
            if (withContext(Dispatchers.IO) { catalog.update() }) { newList = true; showNewList() }
            if (withContext(Dispatchers.IO) { Hadiths.update(getApplication()) }) hadiths = withContext(Dispatchers.IO) { Hadiths.load(getApplication()) }.moved(config?.doors?.moved.orEmpty())
            val json = withContext(Dispatchers.IO) { Cloud.text("published/config", "json") }
            val new = Config.parse(json)
            if (json != null && new != null && new.v != config?.v) {
                prefs.edit().putString("json", json).apply()
                config = new
                words = new.words
            Theme.colors = new.colors
                settings.panel = new.defaults
                hadiths = withContext(Dispatchers.IO) { Hadiths.load(getApplication()) }.moved(new.doors?.moved.orEmpty())
                notice = new.noticeNow(closed = prefs.getString("closed", null))
                remind()
            }
            if (!off("occasions")) withContext(Dispatchers.IO) { OccasionFilms.fetch(getApplication(), occasions, hijriOffset) }
        }
    }

    private fun showNewList() {
        if (!newList || screen != Screen.HOME) return
        newList = false
        viewModelScope.launch { show(withContext(Dispatchers.IO) { catalog.load() }) }
    }

    private suspend fun count(items: List<TextItem>) {
        wordCounts.putAll(withContext(Dispatchers.Default) { items.associate { x -> x.title to x.lines.sumOf { AR.wordCount(it, x.shown != null) } } })
    }

    /** «دقيق» beside the text: the same setting as «التسميع الدقيق», at once, also while reciting. */
    fun toggleStrict() { settings.strict = !settings.strict; live.act { strict = settings.strict } }

    fun applySettings() {
        Theme.textFont = settings.textFont
        speech.useHints = settings.useHints
        speech.offline = settings.offline
        speech.tone = settings.tone
        if (!settings.keepVoice) voice.clear()
        if (!settings.contribute) contribute.stop()
        live.act { autoSkip = settings.autoSkip; strict = settings.strict }
        tilawa.second = settings.second
        if (reading) prepareEars()
    }

    /** The engine of the text being read is loaded as it opens, to be ready when the reader starts. */
    private fun prepareEars() {
        val t = current ?: return
        if (t.marks == null) { if (settings.sounds) sounds.prepare() }
        else if (settings.tilawa) { tilawa.prepare(); if (settings.second) sounds.prepare() }
    }

    private var accountFrom = Screen.SETTINGS
    /** Back from the account: to the screen it was opened from. */
    fun leaveAccount() = show(accountFrom)

    fun show(s: Screen) {
        speech.stop()
        if (s == Screen.ACCOUNT) accountFrom = over?.takeIf { it == Screen.RESULT } ?: Screen.SETTINGS
        over = s
    }

    fun close() {
        if (over == Screen.SETTINGS) { applySettings(); remind() }
        if (over == Screen.RESULT) voice.stopPlaying()
        if (over == Screen.QUIZ) { speech.stop(); quiz?.clearVoices(); quiz = null; account.sync() }
        over = null
        showNewList()
    }

    /** Another category starts from its top. */
    fun pick(c: String) {
        if (c != cat) homeList.requestScrollToItem(0)
        cat = c
        sub = null
    }

    fun pickSub(s: String?) {
        if (s != sub) homeList.requestScrollToItem(0)
        sub = s
    }

    fun toggleFav(t: TextItem) {
        progress.toggleFav(t.title)
        account.sync()
    }

    // region the reader's own texts

    fun isMine(t: TextItem) = userTexts.any { it.title == t.title }

    /** Categories offered when adding or moving a text. */
    /** «نصوصي» and adding a text are offered, unless the panel turned them off. */
    val mineOn get() = config?.userTexts != false

    fun add(t: TextItem) {
        userTexts = userTexts + t
        store.save(userTexts)
        account.sync()
        viewModelScope.launch { count(listOf(t)) }
        cat = MINE
        inHadith = false
        over = null
        open(t)
        if (canOffer(t)) asking = t
    }

    /** A text just added: the reader is asked whether it should be offered to everyone. */
    var asking by mutableStateOf<TextItem?>(null)
    fun canOffer(t: TextItem) = !off("reports") && t.lines.sumOf { it.length + 1 } <= LONGEST

    /** The reader's deleted texts, newest first; each can be brought back for 30 days. */
    var bin by mutableStateOf(store.bin())
        private set

    fun restore(at: Long, t: TextItem) {
        // Another text may have taken its title since.
        val taken = texts.map { it.title }.toSet()
        var title = t.title
        var n = 2
        while (title in taken) title = "${t.title} (${arNum(n++)})"
        val back = t.copy(title = title)
        userTexts = userTexts + back
        store.save(userTexts)
        bin = store.bin().filterNot { it.first == at && it.second == t }
        store.saveBin(bin)
        account.sync()
        viewModelScope.launch { count(listOf(back)) }
    }

    fun delete(t: TextItem) {
        bin = listOf(System.currentTimeMillis() to t) + store.bin()
        store.saveBin(bin)
        userTexts = userTexts.filter { it.title != t.title }
        store.save(userTexts)
        progress.clear(t.title)
        progress.favs = progress.favs - t.title
        wordCounts.remove(t.title)
        account.sync()
    }

    // endregion

    // region reading

    private fun heard(words: List<String>, final: Boolean) {
        live.act {
            heardNow = words.takeLast(8).joinToString(" ") { if (it == Session.UNHEARD) "…" else it }
            feed(words, final)
            if (final) taskStarted()
        }
        voice.note(live.now)
        afterChange()
    }

    fun open(t: TextItem) {
        settings.markOpened(t.title, "cat:" + t.cat)
        speech.stop()
        leftBeside()
        hadith = null
        current = t
        hint = false
        // Shown at first, to learn it by heart; covered once reciting it has begun (Settings.openShown).
        peek = settings.openShown == "shown" || (settings.openShown == "auto" && progress.pos(t.title) == 0 && !progress.done(t.title))
        load(t, null, null, null)
        resumeAt(if (progress.done(t.title)) 0 else progress.pos(t.title))
        reading = true
        prepareEars()
    }

    /** From the list beside a text being read (a wide screen): what was got wrong in it is kept, as on leaving it. */
    private fun leftBeside() { if (reading) progress.recordWeak(live.now, covered = !peek) }

    /** A line or two: always from its beginning. */
    fun open(h: Hadith) {
        speech.stop()
        leftBeside()
        hadith = h
        current = h.item
        hint = false; peek = false
        load(h.item, null, null, null)
        reading = true
        prepareEars()
    }

    private fun load(t: TextItem, s: Set<Int>?, label: String?, r: IntRange?) {
        segs = s; scopeLabel = label; range = r
        live.act { load(t, s) }
    }

    private fun resumeAt(p: Int) = live.act { restore(p) }

    /** Goes on to another part of the same text. */
    private fun start(s: Set<Int>?, label: String? = null, r: IntRange? = null) {
        val t = current ?: return
        speech.stop()
        progress.recordWeak(live.now, covered = !peek)
        load(t, s, label, r)
    }

    fun readRange(r: IntRange) = start(r.toSet(),
        if (r.first == r.last) "مقطع ${arNum(r.first + 1)}" else "مقاطع ${arNum(r.first + 1)}–${arNum(r.last + 1)}", r)

    fun readWhole(resume: Boolean) {
        val t = current ?: return
        start(null)
        if (resume) resumeAt(progress.pos(t.title)) else progress.save(t.title, 0, live.now.words.size)
    }

    fun review(list: List<Int>) {
        over = null
        start(list.toSet(), "مراجعة الأخطاء")
    }

    fun clearProgress() {
        val t = current ?: return
        // (Stopped first: the engine gives its last words then, and they would be saved again.)
        if (segs == null) speech.stop()
        progress.clear(t.title)
        if (segs == null) live.act { resetProgress() }
    }

    fun leave() {
        speech.stop()
        progress.recordWeak(live.now, covered = !peek)
        over = null
        reading = false
        showNewList()
        account.sync()
        feedWidgets()
    }

    fun feedWidgets() = WidgetFeed.refresh(this)

    /** From a widget: a text by its title, or the narrations. Kept until the texts are loaded. */
    var link: android.net.Uri? = null
    /** A tap on a reminder of the a'mal: the home screen opens their sheet. */
    var amalAsked by mutableStateOf(false)

    fun follow(uri: android.net.Uri? = link) {
        link = uri
        if (uri?.scheme != "tasmee3" || texts.isEmpty()) return
        link = null
        if (uri.host == "amal") { if (!off("amal")) { if (screen != Screen.HOME) { if (reading) leave(); close() }; inHadith = false; amalAsked = true } }
        else if (uri.host == "today") {
            val k = if (uri.getQueryParameter("k") == "ziyara") "ziyarat" else "duas"
            com.ahmad.tasmee3.core.Today.items(k, texts).firstOrNull()?.second?.let { if (over != null) close(); inHadith = false; open(it) }
        }
        else if (uri.host == "hadith") { if (!off("hadith")) { if (screen != Screen.HOME) { if (reading) leave(); close() }; inHadith = true } }
        else texts.firstOrNull { it.title == uri.getQueryParameter("t") }?.let {
            if (over != null) close()
            inHadith = false
            open(it)
        }
    }

    fun revealWord() { live.act { revealWord() }; afterChange() }
    fun revealSentence() { live.act { revealSentence() }; afterChange() }

    /** The reader heard these words and says they were right. */
    fun forgive(run: List<Int>) {
        voice.stopPlaying()
        live.act { forgive(run) }
        progress.recordWeak(live.now, covered = !peek)
        afterChange()
    }

    fun listen(run: List<Int>) { speech.stop(); voice.toggle(run) }

    fun startOver() {
        // (The last words heard may finish the text just now: no result page over a text begun again.)
        val page = over
        speech.stop()
        over = page
        progress.recordWeak(live.now, covered = !peek)
        live.act { restart() }
        if (segs == null && hadith == null) current?.let { progress.clear(it.title) }
    }

    private fun afterChange() {
        val s = live.now
        if (reading && segs == null && hadith == null) progress.save(s.title, s.pos, s.words.size)
        if (s.finished && over == null) {
            progress.recordWeak(s, covered = !peek)
            // Known by heart: to the end, covered, and without uncovering a word.
            if (hadith != null && segs == null && !peek && s.words.none { it.revealed }) {
                progress.markDone(s.title)
                progress.hadith.recited(s.title, right = true)
            }
            show(Screen.RESULT)
        }
    }

    // endregion

    /** [r]: only these segments of the text being read; from the list, any text can be picked. */
    fun openQuiz(r: IntRange? = null) {
        speech.stop()
        if (reading) progress.recordWeak(live.now, covered = !peek)
        // The Qur'an has its own test: from a surah being read, or from the Qur'an's tab.
        quiz = QuizModel(this, if (reading) current else null, r, quran = if (reading) current?.cat == QURAN else cat == QURAN)
        over = Screen.QUIZ
    }

    /** What «اختبرني» asks about, chosen at the top of its page: "texts", "quran" or "hadith". */
    fun quizPart(part: String) {
        speech.stop()
        quiz = QuizModel(this, null, null, if (part == "hadith") HadithTest.TEST else null, quran = part == "quran")
    }

    /** [review]: those whose day has come, each recited whole; otherwise questions about what is known. */
    fun openHadithQuiz(review: Boolean) {
        speech.stop()
        quiz = QuizModel(this, null, null, if (review) HadithTest.REVIEW else HadithTest.TEST)
        over = Screen.QUIZ
    }

    fun pickHadith(c: String) {
        if (c != hadithCat) hadithList.requestScrollToItem(0)
        hadithCat = c
    }

    fun plan(titles: List<String>, round: Int) {
        progress.hadith.plan = HadithPlan(System.currentTimeMillis(), titles, round)
        settings.hadithSeen = true
        hadithQuery = ""
        pickHadith(ALL)
        account.sync()
    }

    /** Next words of the expected text, as hints for the recogniser. */
    private fun hintStrings(s: Session): List<String> {
        val plain = s.words.drop(s.pos).take(60).map { AR.stripDiacritics(it.txt) }
        return (plain.distinct() + plain.windowed(3, 2).map { it.joinToString(" ") }).take(100)
    }

    override fun onCleared() { speech.release(); tilawa.release(); sounds.release(); voice.clear() }
}
