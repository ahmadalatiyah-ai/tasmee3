import Foundation
import SwiftUI
import UIKit

/// A problem with a word, or a suggestion, written by the reader.
struct Report: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    /// «كلمة», «اقتراح», «مشكلة» or «شكوى».
    var kind: String
    var text: String? = nil
    var seg: Int? = nil
    var word: String? = nil
    var reason: String? = nil
    var note: String = ""

    var line: String {
        var out = ["[\(kind)]"]
        if let word, let text, let seg { out.append("«\(word)» — \(text)، مقطع \(arNum(seg + 1))") }
        if let reason { out.append(reason) }
        if !note.isEmpty { out.append(note) }
        return out.joined(separator: "\n")
    }
}

/// Reports written in the app, kept on the phone until the reader sends them.
final class Outbox: ObservableObject {
    static let shared = Outbox()
    @Published private(set) var items: [Report] = []

    private static var url: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("reports.json")
    }

    private init() {
        if let u = Self.url, let d = try? Data(contentsOf: u) { items = (try? JSONDecoder().decode([Report].self, from: d)) ?? [] }
    }

    func add(_ r: Report) { items.append(r); save() }
    func clear() { items = []; save() }

    private func save() {
        guard let u = Self.url, let d = try? JSONEncoder().encode(items) else { return }
        try? d.write(to: u, options: .atomic)
    }

    var message: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return "ملاحظات على تطبيق تسميع (آيفون \(v))\n\n" + items.map(\.line).joined(separator: "\n\n")
    }
}

/// The word a report is about.
struct ReportTarget: Identifiable {
    let word: Word
    let text: String
    var id: Int { word.gid }
}

/// «إبلاغ عن كلمة»: what is wrong with this word?
struct ReportView: View {
    let target: ReportTarget
    @Environment(\.dismiss) private var dismiss
    @State private var reason: String?
    @State private var note = ""
    static let reasons = ["أقولها صح وما يلقطها الميكروفون", "تنحسب غلط وأنا قايلها صح", "الكلمة أو التشكيل مكتوب غلط", "كلمة ناقصة أو زايدة", "شي ثاني"]

    private var ready: Bool { reason != nil && (reason != Self.reasons.last || !note.trimmingCharacters(in: .whitespaces).isEmpty) }

    var body: some View {
        NoteSheet(title: "إبلاغ عن كلمة", ready: ready, onSave: {
            Outbox.shared.add(Report(kind: "كلمة", text: target.text, seg: target.word.seg, word: target.word.txt, reason: reason,
                                     note: note.trimmingCharacters(in: .whitespacesAndNewlines)))
        }) {
            VStack(spacing: 2) {
                Text(target.word.txt).font(Theme.text(36))
                TitleText(target.text, 13, ui: .regular).foregroundColor(Theme.sub)
            }
            .frame(maxWidth: .infinity)
            VStack(spacing: 8) {
                ForEach(Self.reasons, id: \.self) { r in
                    let on = r == reason
                    Button { reason = r } label: {
                        HStack {
                            Text(r).font(.system(size: 15, weight: on ? .semibold : .regular))
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundColor(on ? Theme.teal : Theme.faint)
                        }
                        .padding(.horizontal, 14).frame(minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: 14).fill(on ? Theme.tealBg : Theme.card))
                    }
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            NoteField(text: $note, hint: "اكتب تفاصيل إذا تبي (اختياري)", lines: 2)
        }
    }
}

/// «تواصل معنا»: a suggestion, a problem or a complaint.
struct SuggestView: View {
    @State private var kind = "اقتراح"
    @State private var note = ""

    var body: some View {
        NoteSheet(title: "تواصل معنا", ready: !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, onSave: {
            Outbox.shared.add(Report(kind: kind, note: note.trimmingCharacters(in: .whitespacesAndNewlines)))
        }) {
            HStack(spacing: 6) {
                ForEach(["اقتراح", "مشكلة", "شكوى"], id: \.self) { k in
                    Button { kind = k } label: {
                        Text(k).font(.system(size: 14, weight: .semibold)).foregroundColor(kind == k ? Theme.bg : Theme.soft)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(RoundedRectangle(cornerRadius: 11).fill(kind == k ? Theme.ink : Color.clear))
                    }
                    .accessibilityAddTraits(kind == k ? .isSelected : [])
                }
            }
            .padding(6).background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
            NoteField(text: $note, hint: "اكتب لنا اللي ببالك…", lines: 7)
        }
    }
}

private struct NoteField: View {
    @Binding var text: String
    let hint: String
    let lines: Int
    var body: some View {
        TextField("", text: $text, prompt: Text(hint).foregroundColor(Theme.faint), axis: .vertical)
            .lineLimit(lines, reservesSpace: true)
            .font(.system(size: 15))
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
    }
}

/// A sheet with a title, its fields, and a save button that then says it was saved.
private struct NoteSheet<C: View>: View {
    let title: String
    let ready: Bool
    let onSave: () -> Void
    @ViewBuilder let content: () -> C
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var outbox = Outbox.shared
    @State private var saved = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.system(size: 20, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.soft)
                        .frame(width: 40, height: 40).background(Circle().fill(Theme.raised))
                }
                .accessibilityLabel("إغلاق")
            }
            .padding(20)
            if saved {
                VStack(spacing: 14) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 46)).foregroundColor(Theme.teal)
                    Text("انحفظت ملاحظتك، شكراً لك").font(.system(size: 17, weight: .bold))
                    Text("تقدر ترسلها لنا الحين، أو بعدين من الإعدادات.").font(.system(size: 14)).foregroundColor(Theme.sub)
                    ShareLink(item: outbox.message) { big("أرسلها لنا", filled: true) }
                    Button { dismiss() } label: { big("بعدين", filled: false) }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20).padding(.top, 20)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) { content() }.padding(.horizontal, 20).padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                Button { onSave(); withAnimation { saved = true } } label: { big("حفظ", filled: true) }
                    .disabled(!ready).opacity(ready ? 1 : 0.4)
                    .padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
        .foregroundColor(Theme.ink)
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func big(_ t: String, filled: Bool) -> some View {
        Text(t).font(.system(size: 15.5, weight: .bold)).foregroundColor(filled ? Theme.bg : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 16).fill(filled ? Theme.ink : .clear))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(filled ? .clear : Theme.line))
    }
}
