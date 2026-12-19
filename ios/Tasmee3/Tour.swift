import SwiftUI

/// The tour shown the first time: the screen dims, and one control at a time is left lit with a
/// line about it. The home screen has one, and the reading screen its own the first time a text opens.
struct TourStep {
    /// The control it lights (`tourTarget`); nothing is lit if that isn't on the screen.
    let id: String
    let text: String
}

enum Tour {
    static let homeKey = "tourHomeDone", readingKey = "tourReadingDone"

    static let home = [
        TourStep(id: "chips", text: "هذه أقسام النصوص: الأدعية والزيارات والمناجاة وغيرها. و«المفضلة» تجمع ما علّمته بالنجمة."),
        TourStep(id: "today", text: "بطاقة «اليوم»: دعاء اليوم وزيارته، وأعمال هذا اليوم من الشهر الهجري."),
        TourStep(id: "row", text: "اضغط أي نص لتفتحه وتسمّعه من حفظك. وفي القائمة نجمة بجانب كل نص تضيفه إلى المفضلة، ومعها نسبة ما أتممته."),
        TourStep(id: "tab.quran", text: "القرآن الكريم: سمّع السور أو الأجزاء."),
        TourStep(id: "tab.hadith", text: "الروايات: احفظ روايات أهل البيت عليهم السلام وراجعها."),
        TourStep(id: "tab.quiz", text: "اختبرني: أسئلة من مواضع متفرقة مما تحفظ."),
        TourStep(id: "tab.settings", text: "الإعدادات: حجم الخط والمظهر والإشعارات. ومنها تعيد هذه الجولة متى شئت."),
    ]

    static let reading = [
        TourStep(id: "mic", text: "اضغط الميكروفون واقرأ من حفظك، فتظهر كل كلمة تنطقها صحيحة."),
        TourStep(id: "chip.peek", text: "هذا الزر يعرض النص كاملاً لتقرأه أو تراجعه قبل التسميع، ثم يخفيه."),
        TourStep(id: "chip.hint", text: "«تلميح» يُظهر أول حرف من الكلمة التالية إذا نسيتها."),
        TourStep(id: "chip.range", text: "«النطاق» لتسميع مقاطع محددة فقط، أو للبدء من موضع تختاره."),
        TourStep(id: "reveal", text: "«اكشف الكلمة» تُظهر الكلمة التالية إذا توقفت عندها."),
    ]
}

struct TourKey: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Marks a control a tour step can light.
    func tourTarget(_ id: String?) -> some View {
        // Added to what the views inside it mark, not in place of it.
        transformAnchorPreference(key: TourKey.self, value: .bounds) { all, a in if let id { all[id] = a } }
    }

    /// Runs `steps` over this view until done or skipped, once (`key` remembers).
    func tour(_ steps: [TourStep], key: String, active: Bool = true, onEnd: @escaping () -> Void = {}) -> some View {
        overlayPreferenceValue(TourKey.self) { anchors in
            TourOverlay(steps: steps, key: key, active: active, anchors: anchors, onEnd: onEnd)
        }
    }
}

private struct TourOverlay: View {
    let steps: [TourStep]
    let key: String
    let active: Bool
    let anchors: [String: Anchor<CGRect>]
    let onEnd: () -> Void
    @AppStorage private var done: Bool
    @State private var i = 0
    @Environment(\.accessibilityReduceMotion) private var still

    init(steps: [TourStep], key: String, active: Bool, anchors: [String: Anchor<CGRect>], onEnd: @escaping () -> Void) {
        self.steps = steps; self.key = key; self.active = active; self.anchors = anchors; self.onEnd = onEnd
        _done = AppStorage(wrappedValue: false, key)
    }

    var body: some View {
        if active, !done, i < steps.count {
            GeometryReader { g in
                let step = steps[i]
                // Lit only if it is on the screen (a row further down the list isn't).
                // The step's own control, or its stand-in ("id.alt") when that one is off the screen.
                let hole = [step.id, step.id + ".alt"].lazy.compactMap { id -> CGRect? in
                    guard let r = anchors[id].map({ g[$0].insetBy(dx: -6, dy: -6) }) else { return nil }
                    let seen = r.intersection(CGRect(origin: .zero, size: g.size).insetBy(dx: 8, dy: 8))
                    return !seen.isNull && seen.height > r.height * 0.6 ? seen : nil
                }.first
                ZStack {
                    Path { p in
                        p.addRect(CGRect(origin: .zero, size: g.size))
                        if let h = hole { p.addRoundedRect(in: h, cornerSize: CGSize(width: 16, height: 16)) }
                    }
                    .fill(Color.black.opacity(0.66), style: FillStyle(eoFill: true))
                    .contentShape(Rectangle())
                    .onTapGesture { }
                    if let h = hole {
                        // A path, as the hole is: `position` would be mirrored in a right-to-left layout.
                        Path(roundedRect: h, cornerRadius: 16).stroke(Color(hex: 0xE9C46A), lineWidth: 2)
                            .allowsHitTesting(false)
                    }
                    if let h = hole {
                        // An arrow from the line to what it is about.
                        let below = h.midY < g.size.height / 2
                        let x = min(max(h.midX, 48), g.size.width - 48), tip = below ? h.maxY + 3 : h.minY - 3, base = below ? h.maxY + 15 : h.minY - 15
                        Path { p in
                            p.move(to: CGPoint(x: x, y: tip)); p.addLine(to: CGPoint(x: x - 11, y: base)); p.addLine(to: CGPoint(x: x + 11, y: base)); p.closeSubpath()
                        }
                        .fill(Theme.card).allowsHitTesting(false)
                    }
                    caption(step, hole: hole, in: g.size)
                }
                .animation(still ? nil : .easeInOut(duration: 0.25), value: i)
            }
            .ignoresSafeArea()
            .environment(\.layoutDirection, .rightToLeft)
            .accessibilityAddTraits(.isModal)
        }
    }

    /// Under the lit control, or over it when it is low on the screen; in the middle when nothing is lit.
    private func caption(_ step: TourStep, hole: CGRect?, in size: CGSize) -> some View {
        let below = (hole?.midY ?? 0) < size.height / 2
        return VStack(spacing: 0) {
            if let h = hole {
                if below { Spacer().frame(height: h.maxY + 14) } else { Spacer(minLength: 0) }
            } else { Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 12) {
                Text("\(arNum(i + 1)) من \(arNum(steps.count))").font(.system(size: 12.5, weight: .semibold)).foregroundColor(Theme.sub)
                Text(step.text).font(.system(size: 16)).foregroundColor(Theme.ink).lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Button("تخطَّ الجولة") { finish() }.font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.sub)
                        .frame(minHeight: 44)
                    Spacer(minLength: 8)
                    if i > 0 {
                        Button("السابق") { i -= 1 }.font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.teal)
                            .padding(.horizontal, 12).frame(minHeight: 44)
                    }
                    Button { if i + 1 < steps.count { i += 1 } else { finish() } } label: {
                        Text(i + 1 < steps.count ? "التالي" : "تم").font(.system(size: 15, weight: .bold)).foregroundColor(Theme.bg)
                            .fixedSize().padding(.horizontal, 22).frame(minHeight: 44).background(Capsule().fill(Theme.ink))
                    }
                }
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
            .frame(maxWidth: 520)
            .padding(.horizontal, 20)
            if let h = hole {
                if below { Spacer(minLength: 0) } else { Spacer().frame(height: size.height - h.minY + 14) }
            } else { Spacer(minLength: 0) }
        }
        .frame(width: size.width, height: size.height)
    }

    private func finish() { done = true; i = 0; onEnd() }
}

/// After the home tour: what the notices are, and the choice to have them, before the phone asks.
struct NoticesOffer: View {
    let onDone: () -> Void
    @AppStorage(Notices.maxKey) private var most = 2
    @State private var refused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "bell.badge").font(.system(size: 30)).foregroundColor(Theme.teal)
            Text("هل تريد أن يذكّرك التطبيق؟").font(.system(size: 21, weight: .bold)).foregroundColor(Theme.ink)
            Text("يذكّرك بدعاء اليوم، وبمناسبات أهل البيت عليهم السلام، وبليالي الأعمال قبل حلولها. تختار ما تشاء منها وتوقفها متى شئت من الإعدادات.")
                .font(.system(size: 15)).foregroundColor(Theme.soft).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                Text("أكثر ما يصلك في اليوم").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub)
                HStack(spacing: 6) {
                    ForEach(1...3, id: \.self) { n in
                        Button { most = n } label: {
                            Text(n == 1 ? "إشعار واحد" : n == 2 ? "إشعاران" : "ثلاثة").font(.system(size: 14, weight: .semibold))
                                .foregroundColor(most == n ? Theme.bg : Theme.soft)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(RoundedRectangle(cornerRadius: 11).fill(most == n ? Theme.ink : Color.clear))
                        }
                        .accessibilityAddTraits(most == n ? .isSelected : [])
                    }
                }
                .padding(4).background(RoundedRectangle(cornerRadius: 14).fill(Theme.box))
            }
            if refused {
                Text("الإشعارات غير مسموحة لهذا التطبيق. يمكنك السماح بها من إعدادات الجهاز ثم تشغيلها من إعدادات التطبيق.")
                    .font(.system(size: 13)).foregroundColor(Theme.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { Notices.enable { ok in if ok { onDone() } else { refused = true } } } label: {
                Text("فعّل الإشعارات").font(.system(size: 16, weight: .bold)).foregroundColor(Theme.onTeal)
                    .frame(maxWidth: .infinity, minHeight: 52).background(RoundedRectangle(cornerRadius: 16).fill(Theme.tealButton))
            }
            Button(action: onDone) {
                Text(refused ? "إغلاق" : "ليس الآن").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.sub)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(24)
        .background(Theme.sheet.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }
}
