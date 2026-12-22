import SwiftUI
import UIKit

/// Keys for the reading settings, shared by the settings screen and the reading screen.
enum Pref {
    static let fontSize = "fontSize"
    /// From the settings slider or pinching the text while reading.
    static let fontRange: ClosedRange<Double> = 20...56
    static let tashkeel = "showTashkeel"
    static let haptics = "haptics"
    static let reveal = "revealMode"      // "word" or "sentence"
    /// The Qur'an's font: "khatt" (DigitalKhatt, the default), "hafs" (the Complex's Madinah
    /// font) or "amiri". Older values ("madina", "taha") fall back to the default.
    static let quranFont = "quranFont"
    /// The lines of a du'a or ziyara one after another, as in a book, rather than each on its own.
    static let joined = "joinLines"
    /// Days added to the Umm al-Qura date, where the month was seen a day earlier or later.
    /// The reader's own correction of the Hijri date (before 2026-12: `hijriOffset`, an Int).
    static let hijriOffset = "hijriOffset"
    /// "auto" (as the control panel sets it), or "-1", "0", "1" days from Umm al-Qura.
    static let hijriMode = "hijriMode"
    /// How a du'a or ziyara opens: "auto" (shown until reciting it has begun), "shown" or "hidden".
    static let openShown = "openShown"
    /// The du'a text's font: "amiri" or "scheherazade".
    static let textFont = "textFont"
}

struct SettingsView: View {
    @Binding var useHints: Bool
    @Binding var onDevice: Bool
    @Binding var autoSkip: Bool
    @Binding var strict: Bool
    @ObservedObject var session: Session
    @Environment(\.dismiss) private var dismiss

    @AppStorage(Pref.fontSize) private var fontSize = 27.0
    @AppStorage(Pref.tashkeel) private var tashkeel = true
    @AppStorage(Pref.haptics) private var haptics = true
    @AppStorage(Pref.reveal) private var reveal = "word"
    @AppStorage(Pref.quranFont) private var quranFont = "khatt"
    @AppStorage(Pref.joined) private var joined = false
    @AppStorage(MushafFonts.mobileKey) private var mushafOnMobile = false
    @AppStorage(Pref.hijriMode) private var hijriMode = "auto"
    @AppStorage(Pref.openShown) private var openShown = "auto"
    @AppStorage(Pref.textFont) private var textFont = "amiri"
    @AppStorage(Look.key) private var look = Look.auto.rawValue
    @AppStorage("tilawaQuran") private var tilawaQuran = true
    @AppStorage("tilawaDua") private var tilawaDua = true
    @AppStorage("arabicEar") private var arabicEar = true
    @AppStorage("secondEar") private var secondEar = true
    @AppStorage("arabicSecond") private var arabicSecond = true
    @AppStorage("testRecording") private var testRecording = false
    @ObservedObject private var ear = TilawaEar.shared
    @AppStorage(Tone.key) private var tone = true
    @AppStorage(Tone.errorKey) private var errorTone = false
    @AppStorage(Voice.key) private var keepVoice = true
    @AppStorage(Contribute.key) private var contribute = false
    @State private var ungiving = false
    @State private var ungiven: Bool?
    @ObservedObject private var outbox = Outbox.shared
    @State private var suggesting = false
    @State private var sources = false
    @State private var showAccount = false
    @ObservedObject private var account = Account.shared
    @State private var clearing = false
    @State private var forgetting = false
    @State private var learned = Session.HeardMemory.count
    @State private var copied = false
    @AppStorage(Notices.onKey) private var notify = false
    @AppStorage(Notices.occasionsKey) private var notifyOccasions = true
    @AppStorage(Notices.amalKey) private var notifyAmal = true
    @AppStorage(Notices.dailyKey) private var notifyDaily = true
    @AppStorage(Notices.dailyTimeKey) private var notifyTime = 8 * 60
    @AppStorage(Notices.extraKey) private var notifyExtra = true
    @AppStorage(Occasions.themesKey) private var themes = true
    @AppStorage(Tour.homeKey) private var tourHome = true
    @AppStorage(Tour.readingKey) private var tourReading = true
    @State private var refused = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("الإعدادات").font(.system(size: 22, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Text("تم").font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.bg)
                        .padding(.horizontal, 18).frame(height: 38)
                        .background(Capsule().fill(Theme.ink))
                }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if Config.on("accounts") { section("الحساب") {
                        Button { showAccount = true } label: { linkRow(account.email ?? "سجّل الدخول لحفظ تقدّمك على كل أجهزتك", "person.crop.circle") }
                            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    } }

                    section("المظهر") {
                        GlassSwitch(options: Look.allCases.map { ($0.rawValue, $0.label) }, value: look) { look = $0; Occasions.applyLook() }
                    }

                    section("حجم الخط") {
                        VStack(spacing: 12) {
                            Text("اَلسَّلامُ عَلَيْكَ يَا أَبَا عَبْدِ اللهِ")
                                .font(Theme.text(fontSize))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(1).minimumScaleFactor(0.5)
                            HStack(spacing: 12) {
                                Text("أ").font(Theme.text(16)).foregroundColor(Theme.sub)
                                Slider(value: $fontSize, in: Pref.fontRange, step: 1).tint(Theme.teal)
                                Text("أ").font(Theme.text(28)).foregroundColor(Theme.sub)
                                // (The number itself: the size is matched to the control panel's by it, not by eye.)
                                Text(arNum(Int(fontSize))).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                                    .foregroundColor(Theme.ink).frame(minWidth: 30)
                                    .accessibilityLabel("حجم الخط \(arNum(Int(fontSize)))")
                            }
                        }
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }

                    section("خط القرآن الكريم") {
                        GlassSwitch(options: [("khatt", "الخط الرقمي"), ("hafs", "مصحف المدينة"), ("amiri", "أميري")],
                                    value: quranFont == "amiri" || quranFont == "hafs" ? quranFont : "khatt") { quranFont = $0 }
                        Text(quranFont == "amiri" ? "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ" : "بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ")
                            .font(Theme.quran(24, font: quranFont)).foregroundColor(Theme.ink)
                            .frame(maxWidth: .infinity)
                    }

                    section("الكشف بعد القراءة") {
                        GlassSwitch(options: [("word", "كلمة بكلمة"), ("sentence", "الجملة كاملة")], value: reveal) { reveal = $0 }
                        Text(reveal == "word" ? "تظهر كل كلمة بعد أن تقرأها." : "تظهر كلمات المقطع كلها بعد إتمامه، كي لا تراها أثناء القراءة.")
                            .font(.system(size: 12.5)).foregroundColor(Theme.sub)
                    }

                    section("القراءة") {
                        VStack(spacing: 0) {
                            toggle("إظهار التشكيل", "الحركات على الكلمات", $tashkeel)
                            divider
                            toggle("الأسطر متصلة", "يُعرض النص فقرةً متصلة كما في الكتاب، وعلى أول كل مقطع رقمه الصغير", $joined)
                            divider
                            choice("النص عند فتحه", "«تلقائي»: ظاهر حتى تحفظه، ومخفي بعد أن تبدأ تسميعه",
                                   [("auto", "تلقائي"), ("shown", "ظاهر"), ("hidden", "مخفي")], $openShown)
                            divider
                            choice("خط الأدعية والزيارات", nil, [("amiri", "أميري"), ("scheherazade", "شهرزاد")], $textFont)
                            divider
                            toggle("تنزيل المصحف على بيانات الجوال", "نحو ٩٠ ميغابايت مرة واحدة. إذا أُطفئ نزلت على الواي فاي فقط",
                                   Binding(get: { mushafOnMobile }, set: { MushafFonts.shared.onMobile = $0 }))
                            divider
                            toggle("نغمة البداية", "نغمة خفيفة عند بدء الاستماع. لا تُسمع إذا كان الجهاز صامتاً", $tone)
                            divider
                            toggle("اهتزاز عند الخطأ", "يهتز الجهاز عندما تخطئ في كلمة", $haptics)
                            divider
                            toggle("صوت عند الخطأ", "نغمة قصيرة عندما تخطئ في كلمة. لا تُسمع إذا كان الجهاز صامتاً", $errorTone)
                            divider
                            toggle("تسجيل قراءتك للمراجعة", "يبقى التسجيل في جهازك، ويُمسح عند بدء تسميع جديد", $keepVoice)
                            if Contribute.offered {
                                divider
                                toggle("ساهم بتسجيلاتك", "يُرسَل صوت تسميعك مع النص وما علّمه التطبيق فيه، بلا اسمك ولا حسابك، ليُدرَّب عليه محرّك يفهم أصوات عامة القرّاء. لا يُرسَل شيء ما لم تفعّل هذا الخيار، ولك أن توقفه متى شئت", $contribute)
                                divider
                                Button { ungiving = true } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("احذف ما ساهمتُ به").font(.system(size: 15)).foregroundColor(Theme.ink)
                                        Text(ungiven == nil ? "يحذف كل ما أُرسل من هذا الجهاز" : ungiven == true ? "حُذف ✓" : "تعذّر الحذف، حاول عند توفّر الاتصال")
                                            .font(.system(size: 12.5)).foregroundColor(Theme.sub).multilineTextAlignment(.leading)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 54)
                                    .contentShape(Rectangle())
                                }
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }

                    section("الإشعارات والمناسبات") {
                        VStack(spacing: 0) {
                            toggle("الإشعارات", refused ? "غير مسموحة لهذا التطبيق. اسمح بها من إعدادات الجهاز ثم شغّلها هنا" : "يذكّرك التطبيق من الجهاز نفسه، دون إنترنت",
                                   Binding(get: { notify }, set: { on in
                                       if on { Notices.enable { refused = !$0 } } else { notify = false }
                                   }))
                            if notify {
                                divider
                                toggle("مناسبات أهل البيت عليهم السلام", "صباح يوم المناسبة", $notifyOccasions)
                                divider
                                toggle("ليالي الأعمال", "عصر اليوم الذي قبل الليلة", $notifyAmal)
                                divider
                                toggle("دعاء اليوم", "تذكير يومي في الوقت الذي تختاره", $notifyDaily)
                                if notifyDaily {
                                    DatePicker("وقت التذكير", selection: Binding(
                                        get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(notifyTime) * 60) },
                                        set: { let k = Calendar.current.dateComponents([.hour, .minute], from: $0); notifyTime = (k.hour ?? 8) * 60 + (k.minute ?? 0) }),
                                               displayedComponents: .hourAndMinute)
                                        .font(.system(size: 15)).tint(Theme.teal)
                                        .padding(.horizontal, 16).frame(minHeight: 56)
                                }
                                divider
                                toggle("تذكيرات أخرى", "الأدعية والزيارات والسور في أوقاتها", $notifyExtra)
                            }
                            divider
                            toggle("مظاهر المناسبات", "بطاقة في الصفحة الرئيسية يوم المناسبة، ومظهر داكن في أيام الحزن", $themes)
                        }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }

                    section("التاريخ الهجري") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("اليوم \(Amal.hijri(Date()).text) \(arNum(Amal.hijri(Date()).y)). «تلقائي» يتبع رؤية الهلال كما تُضبط في التطبيق كل شهر، والباقي بتقويم أم القرى")
                                .font(.system(size: 13)).foregroundColor(Theme.sub)
                                .id(hijriMode)
                            GlassSwitch(options: [("auto", "تلقائي"), ("-1", "يوم قبله"), ("0", "أم القرى"), ("1", "يوم بعده")], value: hijriMode, inCard: true) { hijriMode = $0 }
                        }
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }

                    section("متقدم") {
                        VStack(spacing: 0) {
                            toggle("محرك «تلاوة» للقرآن الكريم", tilawaNote, $tilawaQuran)
                            divider
                            toggle("رأي ثانٍ في القرآن الكريم", "يستمع محرك آبل مع «تلاوة»، فإن سمع كلمةً غير كلمة النص أعادك إليها. يحتاج إلى الإنترنت", $secondEar)
                            divider
                            if ArabicEar.shipped {
                                toggle("الرأي الثاني بمحرك الأصوات العربي (تجريبي)", "يسمع محرك الأصوات العربي مع «تلاوة» بدل محرك آبل، على الجهاز من دون إنترنت. إن أُطفئ عاد الرأي الثاني إلى آبل", $arabicSecond)
                                divider
                            }
                            choice("محرك الأدعية والزيارات (تجريبي)", duaEngineNote,
                                   (ArabicEar.shipped ? [("0", "الأصوات")] : []) + [("1", "تلاوة"), ("2", "آبل")], duaEngine)
                            divider
                            #if DEBUG
                            toggle("سجّل قراءتي للاختبار (مؤقت)", testRecordingNote, $testRecording)
                            divider
                            #endif
                            toggle("تزويد آبل بالنص المتوقع", "يساعد في التعرّف على الكلمات النادرة", $useHints)
                            divider
                            toggle("المعالجة على الجهاز فقط", "من دون إنترنت، ودقتها أقل غالباً", $onDevice)
                            divider
                            toggle("تجاوز الكلمات غير المسموعة تلقائياً", nil, $autoSkip)
                                .disabled(strict).opacity(strict ? 0.4 : 1)
                            divider
                            toggle("التسميع الدقيق", "لا يتجاوز كلمة تركتها أو قرأتها خطأ، ويتوقف عندها حتى تقرأها أو تكشفها. يتسامح فقط مع أخطاء السماع", $strict)
                            divider
                            Button { forgetting = true } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("ما تعلّمه التطبيق من صوتك").font(.system(size: 15)).foregroundColor(Theme.ink)
                                    Text(learned == 0 ? "حين تضغط «قرأتها صحيحة» على كلمة، يتذكر ما سمعه منك فلا يعدّه خطأً مرة أخرى"
                                         : "\(arNum(learned)) كلمة. اضغط لينساها")
                                        .font(.system(size: 12.5)).foregroundColor(Theme.sub).multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 54)
                                .contentShape(Rectangle())
                            }
                            .disabled(learned == 0)
                            divider
                            Button {
                                UIPasteboard.general.string = session.log.joined(separator: "\n")
                                copied = true
                            } label: {
                                HStack {
                                    Text(copied ? "نُسخ السجل ✓" : "نسخ سجل الجلسة").font(.system(size: 15))
                                    Spacer()
                                    Text("\(arNum(session.log.count)) حدث").font(.system(size: 12.5)).foregroundColor(Theme.sub)
                                }
                                .padding(.horizontal, 16).frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }

                    if Config.on("reports") { section("تواصل معنا") {
                        VStack(spacing: 0) {
                            Button { suggesting = true } label: { linkRow("اقتراح أو مشكلة أو شكوى", "bubble.left") }
                            if !outbox.items.isEmpty {
                                divider
                                Button { outbox.flush() } label: { linkRow(outbox.sending ? "جارٍ إرسال ملاحظاتك…" : "ملاحظات لم تُرسل (\(arNum(outbox.items.count))). أعد المحاولة", "paperplane") }
                                divider
                                Button { clearing = true } label: { linkRow("مسح الملاحظات التي لم تُرسل", "trash") }
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                        Text("إذا وجدت مشكلة في كلمة، فاضغط عليها مطوّلاً أثناء القراءة واختر «إبلاغ عن الكلمة».")
                            .font(.system(size: 12.5)).foregroundColor(Theme.sub)
                    } }

                    Button { tourHome = false; tourReading = false; dismiss() } label: { linkRow("إعادة الجولة التعريفية", "sparkle.magnifyingglass") }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))

                    section("مساعدة") {
                        VStack(spacing: 0) {
                            help("كيف أبدأ التسميع؟", "اختر نصاً، ثم اضغط الميكروفون واقرأ من حفظك. تظهر كل كلمة تنطقها صحيحة. وإذا نسيت كلمة فاضغط «تلميح» ليظهر أول حرف منها، أو «اكشف الكلمة».")
                            divider
                            help("ما معنى الألوان؟", "لون الكتابة العادي: قراءة صحيحة. الأحمر: خطأ. البرتقالي: كلمة لم يسمعها التطبيق فتجاوزها. الرمادي: نص اختياري بين [ ]. الأصفر: كلمات أخطأت فيها من قبل.")
                            divider
                            help("كيف أستخدم المفضلة؟", "اضغط النجمة بجانب النص ليُضاف إلى المفضلة، ثم اضغط «المفضلة» أعلى القائمة لتجد نصوصك بالترتيب الذي أضفتها به. واضغط النجمة مرة أخرى لإزالته منها.")
                            divider
                            help("كيف أحفظ الروايات؟", "اضغط «الروايات» أسفل الشاشة، واختر رواية واقرأها حتى تحفظها، ثم افتحها وسمّعها. إذا أكملتها من حفظك دون أن تكشف منها كلمة حُسبت في عدد ما حفظته.")
                            divider
                            help("ما هي خطة الأربعين؟", "أربعون رواية تختارها من كل الأقسام، أو من أقسام تحددها، أو واحدة واحدة. يعرض لك التطبيق التالية منها، ويعود إليك ما حفظته للمراجعة بعد يوم، ثم ٣ أيام، ثم أسبوع، ثم كل شهر. وإذا أخطأت في المراجعة عادت إليك الرواية في اليوم التالي.")
                            divider
                            help("كيف أختبر نفسي في الروايات؟", "افتح «الروايات» ثم اضغط «اختبرني». تكون الأسئلة مما حفظته فقط: تكمل الرواية، أو تسمّعها من موضوعها، أو تختار قائلها.")
                            divider
                            help("كيف أقرأ والنص ظاهر؟", "اضغط «إظهار الكل» ثم الميكروفون. يظهر النص كله، وتُظلَّل الكلمة التي وصلت إليها وتتقدّم معك.")
                            divider
                            help("لماذا تظهر بعض الكلمات بالبرتقالي؟", "ربما نطقتها صحيحة ولم يتعرّف عليها الجهاز، خصوصاً الكلمات النادرة. راجعها في «مراجعة القراءة» وتأكد منها.")
                            divider
                            help("كيف أسمع قراءتي؟", "بعد التسميع افتح «مراجعة القراءة»، واضغط زر التشغيل عند الكلمة لتسمع ما قلته. إن كانت قراءتك صحيحة فاضغط «قرأتها صحيحة» ليُحذف الخطأ من نتيجتك، ويتذكر التطبيق ما سمعه منك فلا يعدّه خطأً مرة أخرى.")
                            divider
                            help("ما هو «التسميع الدقيق»؟", "خيار في «متقدم». إذا شغّلته توقف التطبيق عند كل كلمة لم يسمعها صحيحة، ولم يتجاوزها حتى تعيدها أو تضغط «اكشف الكلمة». وقد يطلب منك إعادة كلمة قرأتها صحيحة إذا لم يتعرّف عليها الجهاز.")
                            divider
                            help("ما هو «اختبرني»؟", "تظهر لك بداية مقطع من موضع عشوائي، وتكمله أنت من حفظك. كل كلمة تكشفها تُحسب خطأً، وفي النهاية ترى نتيجتك وتعيد الأسئلة التي أخطأت فيها.")
                            divider
                            help("النطاق والمراجعة", "من «النطاق» يمكنك تسميع مقاطع محددة فقط. وبعد الانتهاء، يعيد لك «راجع الأخطاء» المقاطع التي أخطأت فيها.")
                        }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }

                    Button { sources = true } label: { linkRow("المصادر", "books.vertical") }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                }
                .padding(20)
            }
        }
        .foregroundColor(Theme.ink)
        .readable()
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .sheet(isPresented: $suggesting) { SuggestView() }
        .sheet(isPresented: $sources) { SourcesView() }
        .sheet(isPresented: $showAccount) { AccountView() }
        .confirmationDialog("هل تريد حذف كل ما أرسلته من تسجيلات؟", isPresented: $ungiving, titleVisibility: .visible) {
            Button("احذف", role: .destructive) { Task { ungiven = await Contribute.deleteAll() } }
            Button("إلغاء", role: .cancel) {}
        }
        .confirmationDialog("هل تريد أن ينسى التطبيق ما تعلّمه من صوتك؟", isPresented: $forgetting, titleVisibility: .visible) {
            Button("انسَ", role: .destructive) { Session.HeardMemory.forget(); learned = 0 }
            Button("إلغاء", role: .cancel) {}
        }
        .confirmationDialog("هل تريد مسح الملاحظات التي لم تُرسل؟", isPresented: $clearing, titleVisibility: .visible) {
            Button("مسح", role: .destructive) { outbox.clear() }
            Button("إلغاء", role: .cancel) {}
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 16)
    }

    private func linkRow(_ t: String, _ icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 16)).foregroundColor(Theme.teal).frame(width: 24)
            Text(t).font(.system(size: 15)).foregroundColor(Theme.ink)
            Spacer()
        }
        .padding(.horizontal, 16).frame(minHeight: 52).contentShape(Rectangle())
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub)
            content()
        }
    }

    /// Tilawa (tilawa.dev), credited as its licence asks.
    #if DEBUG
    private var testRecordingNote: String {
        let n = TestRecording.count
        return "يحفظ صوتك في كل قراءة على هذا الجهاز ليُختبر عليه التسميع، ولا يُرسل إلى أي مكان"
            + (n == 0 ? "" : ". المحفوظ: \(arNum(n)) قراءة")
    }
    #endif

    private var tilawaNote: String {
        let base = "يتعرّف على تلاوتك على الجهاز بدقة أعلى بكثير من آبل، ومن دون إنترنت. من مشروع Tilawa ‏(tilawa.dev)"
        switch ear.state {
        case .loading(let f): return base + "\nيُنزَّل الآن (\(arNum(Int(f * 100)))٪)…"
        case .failed: return base + "\nتعذّر تنزيله، وسيُعاد المحاولة عند التسميع القادم"
        case .ready: return base
        case .none: return base + "\nيُنزَّل مرة واحدة (نحو ٣٣ ميغابايت) عند أول تسميع للقرآن"
        }
    }

    /// One choice for what hears a du'a: the Arabic sounds engine, «تلاوة», or Apple's. Kept in the two switches the engines already read.
    private var duaEngine: Binding<String> {
        Binding(get: { ArabicEar.shipped && arabicEar ? "0" : tilawaDua ? "1" : "2" },
                set: { arabicEar = $0 == "0"; tilawaDua = $0 != "2" })
    }

    private var duaEngineNote: String {
        switch duaEngine.wrappedValue {
        case "0": return "يسمع الحروف كما نُطقت، فيعرف الكلمة إذا قيلت مكانها كلمةٌ أخرى. على الجهاز، من دون إنترنت"
        case "1": return "محرك «تلاوة» على الجهاز، من دون إنترنت"
        default: return "محرك الآيفون نفسه، وقد يحتاج إلى الإنترنت"
        }
    }

    private func toggle(_ t: String, _ sub: String?, _ v: Binding<Bool>) -> some View {
        Toggle(isOn: v) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.system(size: 15))
                if let sub { Text(sub).font(.system(size: 12)).foregroundColor(Theme.sub) }
            }
        }
        .tint(Theme.teal)
        .padding(.horizontal, 16).frame(minHeight: 56)
    }

    private func choice(_ t: String, _ sub: String?, _ options: [(String, String)], _ v: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.system(size: 15))
                if let sub { Text(sub).font(.system(size: 12)).foregroundColor(Theme.sub) }
            }
            GlassSwitch(options: options, value: v.wrappedValue, inCard: true) { v.wrappedValue = $0 }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func help(_ q: String, _ a: String) -> some View {
        DisclosureGroup {
            Text(a).font(.system(size: 14)).foregroundColor(Theme.soft)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 12)
        } label: {
            Text(q).font(.system(size: 15)).foregroundColor(Theme.ink)
        }
        .tint(Theme.sub)
        .padding(.horizontal, 16).frame(minHeight: 52)
    }
}

/// «المصادر»: the books the texts go back to, and thanks for the arrangement. The same list as android Sources.kt.
private struct SourcesView: View {
    @Environment(\.dismiss) private var dismiss
    private static let groups: [(String, [(String, String)])] = [
        ("القرآن الكريم", [("مصحف المدينة النبوية", "مجمع الملك فهد لطباعة المصحف الشريف")]),
        ("الأدعية والزيارات والأعمال", [("مفاتيح الجنان", "الشيخ عباس القمي"), ("الصحيفة السجادية", "الإمام زين العابدين عليه السلام"), ("مصباح المتهجد", "الشيخ الطوسي"), ("المصباح، والبلد الأمين", "الشيخ الكفعمي"), ("إقبال الأعمال، ومهج الدعوات، وجمال الأسبوع", "السيد ابن طاووس"), ("بحار الأنوار", "العلامة المجلسي")]),
        ("الخطب والروايات", [("نهج البلاغة", "جمع الشريف الرضي"), ("الكافي", "الشيخ الكليني"), ("كامل الزيارات", "الشيخ ابن قولويه"), ("ثواب الأعمال، ومن لا يحضره الفقيه، والأمالي", "الشيخ الصدوق"), ("غرر الحكم", "الآمدي")]),
        ("الرثاء والشعر", [("ديوان السيد حيدر الحلي", "تحقيق علي الخاقاني"), ("نيل الأماني", "الشيخ حسن الدمستاني"), ("النصاريات الكبرى", "الشيخ محمد نصار"), ("الجمرات الودية", "الملا عطية الجمري")]),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("المصادر").font(.system(size: 22, weight: .bold))
                Spacer()
                Button("تم") { dismiss() }.font(.system(size: 15, weight: .bold)).foregroundColor(Theme.bg)
                    .padding(.horizontal, 18).frame(minHeight: 44).background(Capsule().fill(Theme.ink))
            }
            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("الكتب التي ترجع إليها نصوص التطبيق.").font(.system(size: 14)).foregroundColor(Theme.sub)
                    ForEach(Self.groups, id: \.0) { name, books in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(name).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub).accessibilityAddTraits(.isHeader)
                            VStack(spacing: 0) {
                                ForEach(books, id: \.0) { book, by in
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(book).font(Theme.text(18, bold: true))
                                        Text(by).font(.system(size: 12.5)).foregroundColor(Theme.sub)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16).padding(.vertical, 7)
                                    .accessibilityElement(children: .combine)
                                    if book != books.last?.0 { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 16) }
                                }
                            }
                            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("شكر وتقدير").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub).accessibilityAddTraits(.isHeader)
                        Text("استعنّا ببرنامج «حقيبة المؤمن» في تقسيم الأدعية والزيارات وترتيبها، فلهم منا جزيل الشكر.").font(.system(size: 15)).lineSpacing(5)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.tealBg))
                    }
                }
                .padding(20)
            }
        }
        .foregroundColor(Theme.ink)
        .readable()
        .background(Theme.bg.ignoresSafeArea())
        // A sheet does not take the app's direction with it.
        .environment(\.layoutDirection, .rightToLeft)
    }
}
