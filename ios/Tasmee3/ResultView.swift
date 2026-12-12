import SwiftUI

/// «مراجعة»: how the reading went, the segments to look at again, and what to do next.
struct ResultView: View {
    @ObservedObject var session: Session
    let title: String
    let onReview: ([Int]) -> Void
    let onAgain: () -> Void
    let onOther: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var passed: [Word] { session.words.prefix(session.pos).filter { !$0.opt && !$0.prior } }
    private var good: Int { passed.filter { $0.state == .shown && !$0.revealed && !session.errAt.contains($0.id) }.count }
    private var revealed: Int { passed.filter(\.revealed).count }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(session.finished ? "النتيجة" : "مراجعة").font(.system(size: 20, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.soft)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Theme.raised))
                }
                .accessibilityLabel("إغلاق")
            }
            .padding(.horizontal, 20).padding(.top, 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.finished ? (session.weakIDs.isEmpty ? "ما شاء الله، بدون ولا غلط" : "أحسنت، أكملت النص") : title)
                            .font(Theme.text(26, bold: true))
                        Text(summaryLine).font(.system(size: 14)).foregroundColor(Theme.sub)
                    }

                    HStack(spacing: 8) {
                        stat(arNum(good), "صحيحة", Theme.teal)
                        stat(arNum(session.missedCount), "لم تُسمع", Theme.orange)
                        stat(arNum(revealed), "كشفتها", Theme.ink.opacity(0.7))
                        stat(arNum(session.errs), "أخطاء", Theme.red)
                    }

                    if session.weakSegs.isEmpty {
                        Text(session.pos == 0 ? "ابدأ القراءة وبتطلع هنا الكلمات اللي تحتاج مراجعة." : "ما فيه كلمات تحتاج مراجعة لين الحين.")
                            .font(.system(size: 14)).foregroundColor(Theme.sub)
                            .padding(.top, 10)
                    } else {
                        Text("للمراجعة").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub)
                        VStack(spacing: 0) {
                            ForEach(session.weakSegs, id: \.self) { seg in segRow(seg) }
                        }
                    }
                }
                .padding(20)
            }

            VStack(spacing: 10) {
                if !session.weakSegs.isEmpty {
                    Button { onReview(session.weakSegs); dismiss() } label: {
                        HStack(spacing: 6) {
                            Text("راجع الأخطاء").font(.system(size: 15, weight: .bold))
                            Text("(\(arNum(session.weakSegs.count)) \(session.weakSegs.count == 1 ? "مقطع" : "مقاطع"))")
                                .font(.system(size: 14)).opacity(0.7)
                        }
                        .foregroundColor(Theme.bg)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.ink))
                    }
                }
                HStack(spacing: 10) {
                    outline("أعد التسميع") { onAgain(); dismiss() }
                    outline("نص آخر") { dismiss(); onOther() }
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 16)
            .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0x1C2629)).frame(height: 1) }
        }
        .foregroundColor(Theme.ink)
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var summaryLine: String {
        var parts: [String] = []
        if let a = session.accuracy { parts.append("الدقة \(arNum(a))٪") }
        parts.append("وصلت \(arNum(session.pos)) من \(arNum(session.words.count)) كلمة")
        return parts.joined(separator: " · ")
    }

    private func stat(_ n: String, _ label: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text(n).font(.system(size: 24, weight: .bold)).foregroundColor(c)
            Text(label).font(.system(size: 12)).foregroundColor(Theme.sub)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
    }

    /// One segment, with the words to look at coloured.
    private func segRow(_ seg: Int) -> some View {
        let ws = session.words.filter { $0.seg == seg }
        let weak = Set(session.weakIDs)
        let line = ws.reduce(Text("")) { acc, w in
            let c: Color
            if session.errAt.contains(w.id) { c = Theme.red }
            else if w.state == .missed { c = Theme.orange }
            else if w.revealed { c = Color(hex: 0xF4D98B) }
            else if w.opt { c = Theme.optional }
            else { c = Theme.ink.opacity(weak.contains(w.id) ? 1 : 0.75) }
            return acc + Text(w.txt + " ").foregroundColor(c)
        }
        return VStack(alignment: .leading, spacing: 4) {
            Text("مقطع \(arNum(seg + 1))").font(.system(size: 12)).foregroundColor(Theme.sub)
            line.font(Theme.text(20)).lineSpacing(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0x1C2629)).frame(height: 1) }
    }

    private func outline(_ t: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
        }
    }
}
