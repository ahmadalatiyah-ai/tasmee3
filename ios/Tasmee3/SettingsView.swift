import SwiftUI
import UIKit

/// Keys for the reading settings, shared by the settings screen and the reading screen.
enum Pref {
    static let fontSize = "fontSize"
    static let tashkeel = "showTashkeel"
    static let haptics = "haptics"
    static let reveal = "revealMode"      // "word" or "sentence"
}

struct SettingsView: View {
    @Binding var useHints: Bool
    @Binding var onDevice: Bool
    @Binding var autoSkip: Bool
    @ObservedObject var session: Session
    @Environment(\.dismiss) private var dismiss

    @AppStorage(Pref.fontSize) private var fontSize = 27.0
    @AppStorage(Pref.tashkeel) private var tashkeel = true
    @AppStorage(Pref.haptics) private var haptics = true
    @AppStorage(Pref.reveal) private var reveal = "word"
    @AppStorage(Look.key) private var look = Look.auto.rawValue
    @AppStorage(Tone.key) private var tone = true
    @ObservedObject private var outbox = Outbox.shared
    @State private var suggesting = false
    @State private var clearing = false
    @State private var copied = false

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
                    section("المظهر") {
                        HStack(spacing: 6) {
                            ForEach(Look.allCases, id: \.self) { l in
                                segButton(l.label, on: look == l.rawValue) { look = l.rawValue; l.apply() }
                            }
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }

                    section("حجم الخط") {
                        VStack(spacing: 12) {
                            Text("اَلسَّلامُ عَلَيْكَ يَا أَبَا عَبْدِ اللهِ")
                                .font(Theme.text(fontSize))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(1).minimumScaleFactor(0.5)
                            HStack(spacing: 12) {
                                Text("أ").font(Theme.text(16)).foregroundColor(Theme.sub)
                                Slider(value: $fontSize, in: 20...38, step: 1).tint(Theme.teal)
                                Text("أ").font(Theme.text(28)).foregroundColor(Theme.sub)
                            }
                        }
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }

                    section("الكشف بعد القراءة") {
                        HStack(spacing: 6) {
                            segButton("كلمة كلمة", on: reveal == "word") { reveal = "word" }
                            segButton("الجملة كاملة", on: reveal == "sentence") { reveal = "sentence" }
                        }
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                        Text(reveal == "word" ? "تظهر كل كلمة بعد ما تقراها." : "تظهر كلمات المقطع كلها لما تكمّله، عشان ما تشوف وانت تقرا.")
                            .font(.system(size: 12.5)).foregroundColor(Theme.sub)
                    }

                    section("القراءة") {
                        VStack(spacing: 0) {
                            toggle("إظهار التشكيل", "الحركات على الكلمات", $tashkeel)
                            divider
                            toggle("نغمة البداية", "نغمة خفيفة لما يبدأ الميكروفون يسمع. ما تطلع إذا التلفون صامت", $tone)
                            divider
                            toggle("اهتزاز عند الخطأ", "التلفون يهتز لما تغلط بكلمة", $haptics)
                        }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }

                    section("تواصل معنا") {
                        VStack(spacing: 0) {
                            Button { suggesting = true } label: { linkRow("اقتراح أو مشكلة أو شكوى", "bubble.left") }
                            if !outbox.items.isEmpty {
                                divider
                                Button { outbox.flush() } label: { linkRow(outbox.sending ? "نرسل ملاحظاتك…" : "ملاحظات ما انرسلت (\(arNum(outbox.items.count))). حاول مرة ثانية", "paperplane") }
                                divider
                                Button { clearing = true } label: { linkRow("امسح الملاحظات اللي ما انرسلت", "trash") }
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                        Text("إذا كلمة فيها مشكلة، اضغط عليها مطوّلاً وانت تقرا واختر «إبلاغ عن الكلمة».")
                            .font(.system(size: 12.5)).foregroundColor(Theme.sub)
                    }

                    section("مساعدة") {
                        VStack(spacing: 0) {
                            help("كيف أسمّع؟", "اختر نص، اضغط الميكروفون واقرا من حفظك. كل كلمة تقولها صح تظهر. إذا علقت اضغط «تلميح» عشان يطلع أول حرف، أو «اكشف الكلمة».")
                            divider
                            help("وش معنى الألوان؟", "لون الكتابة العادي: قريتها صح. الأحمر: غلط. البرتقالي: التطبيق ما سمعها وكمّل. الرمادي: نص اختياري بين [ ]. الأصفر: كلمات غلطت فيها قبل.")
                            divider
                            help("أبي أقرا والنص ظاهر", "اضغط «إظهار الكل» وبعدها الميكروفون. النص يطلع كله، والكلمة اللي وصلتها تتظلل وتمشي معك.")
                            divider
                            help("ليش بعض الكلمات برتقالية؟", "يمكن قلتها صح وآبل ما فهمها، خصوصاً الكلمات النادرة. راجعها في «مراجعة» وتأكد منها.")
                            divider
                            help("وش هو «اختبرني»؟", "يطلع لك بداية مقطع من مكان عشوائي وانت تكمّله من حفظك. كل كلمة تكشفها تنحسب غلط، وفي الآخر تشوف نتيجتك وتعيد الأسئلة اللي غلطت فيها.")
                            divider
                            help("النطاق والمراجعة", "من «النطاق» تقدر تسمّع مقاطع معينة بس. وبعد ما تخلص، «راجع الأخطاء» يعيد لك المقاطع اللي غلطت فيها.")
                        }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }

                    section("متقدم") {
                        VStack(spacing: 0) {
                            toggle("تلميح النص المتوقع لآبل", "يساعد التعرّف على الكلمات النادرة", $useHints)
                            divider
                            toggle("المعالجة على الجهاز فقط", "بدون إنترنت، وغالباً أقل دقة", $onDevice)
                            divider
                            toggle("تخطي تلقائي للكلمات الضائعة", nil, $autoSkip)
                            divider
                            Button {
                                UIPasteboard.general.string = session.log.joined(separator: "\n")
                                copied = true
                            } label: {
                                HStack {
                                    Text(copied ? "نسخت السجل ✓" : "نسخ سجل الجلسة").font(.system(size: 15))
                                    Spacer()
                                    Text("\(arNum(session.log.count)) حدث").font(.system(size: 12.5)).foregroundColor(Theme.sub)
                                }
                                .padding(.horizontal, 16).frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    }
                }
                .padding(20)
            }
        }
        .foregroundColor(Theme.ink)
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .sheet(isPresented: $suggesting) { SuggestView() }
        .confirmationDialog("تمسح الملاحظات اللي ما انرسلت؟", isPresented: $clearing, titleVisibility: .visible) {
            Button("امسح", role: .destructive) { outbox.clear() }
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

    private func segButton(_ t: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 14, weight: .semibold))
                .foregroundColor(on ? Theme.bg : Theme.soft)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 11).fill(on ? Theme.ink : Color.clear))
        }
        .accessibilityAddTraits(on ? .isSelected : [])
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
