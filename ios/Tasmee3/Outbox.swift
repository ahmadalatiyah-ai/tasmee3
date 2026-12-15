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
}

/// Reports go to the control panel, and to the app's Google Form, which fills a sheet and
/// emails the owner. Nothing about the reader is sent.
/// The same form and fields as android/…/Reports.kt.
private enum ReportForm {
    static let url = URL(string: "https://docs.google.com/forms/d/e/1FAIpQLScUXCSD4AgS5ZfBLsuKjW4IG1zJHIw_L-4RQkS7AxZmKEzOjw/formResponse")!

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

    /// To the control panel. Sent again after a failure it has the same name, so it's never there twice.
    static func toPanel(_ r: Report) async -> Bool {
        guard let u = Cloud.url("reports", "&documentId=\(r.id.uuidString)") else { return false }
        func s(_ v: String, _ max: Int) -> [String: String] { ["stringValue": String(String.UnicodeScalarView(v.unicodeScalars.prefix(max)))] }
        var f: [String: Any] = ["kind": s(r.kind, 40), "note": s(r.note, 5000), "app": s("آيفون \(version)", 60),
                                "at": ["integerValue": String(Int(r.date.timeIntervalSince1970 * 1000))]]
        if let t = r.text { f["text"] = s(t, 400) }
        if let w = r.word { f["word"] = s(w, 200) }
        if let w = r.reason { f["reason"] = s(w, 200) }
        if let n = r.seg { f["seg"] = ["integerValue": String(n)] }
        var q = URLRequest(url: u, timeoutInterval: 20)
        q.httpMethod = "POST"
        q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        q.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": f])
        guard let (_, a) = try? await URLSession.shared.data(for: q), let code = (a as? HTTPURLResponse)?.statusCode else { return false }
        return code == 200 || code == 409
    }

    static func body(_ r: Report) -> Data {
        let fields: [(String, String)] = [
            ("entry.1599847490", r.kind), ("entry.1656215561", r.text ?? ""),
            ("entry.1302643095", r.seg.map { String($0 + 1) } ?? ""), ("entry.1571841049", r.word ?? ""),
            ("entry.1890427857", r.reason ?? ""), ("entry.1111091750", r.note),
            ("entry.1081303400", "آيفون \(version)"),
        ]
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return Data(fields.map { $0.0 + "=" + ($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") }
            .joined(separator: "&").utf8)
    }

    /// A closed form answers 200 too, but from another page.
    static func send(_ r: Report) async -> Bool {
        guard await toPanel(r) else { return false }
        var q = URLRequest(url: url, timeoutInterval: 20)
        q.httpMethod = "POST"
        q.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        q.httpBody = body(r)
        guard let (_, answer) = try? await URLSession.shared.data(for: q), let http = answer as? HTTPURLResponse else { return false }
        return http.statusCode == 200 && http.url?.lastPathComponent == "formResponse"
    }
}

/// Reports written in the app, kept on the phone until they have been received.
@MainActor
final class Outbox: ObservableObject {
    static let shared = Outbox()
    @Published private(set) var items: [Report] = []
    @Published private(set) var sending = false

    private static var url: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("reports.json")
    }

    private init() {
        if let u = Self.url, let d = try? Data(contentsOf: u) { items = (try? JSONDecoder().decode([Report].self, from: d)) ?? [] }
    }

    func add(_ r: Report) { items.append(r); save(); flush() }
    func clear() { items = []; save() }

    /// Sends what is waiting, oldest first; what fails stays for the next time.
    func flush() {
        guard !sending, !items.isEmpty else { return }
        sending = true
        Task {
            while let r = items.first, await ReportForm.send(r) {
                items.removeAll { $0.id == r.id }
                save()
            }
            sending = false
        }
    }

    private func save() {
        guard let u = Self.url, let d = try? JSONEncoder().encode(items) else { return }
        try? d.write(to: u, options: .atomic)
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
    static let reasons = ["أنطقها صحيحة ولا يلتقطها الميكروفون", "تُحسب خطأً مع أنني نطقتها صحيحة", "خطأ في كتابة الكلمة أو تشكيلها", "كلمة ناقصة أو زائدة", "سبب آخر"]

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
            NoteField(text: $note, hint: "اكتب التفاصيل إن أردت (اختياري)", lines: 2)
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
            NoteField(text: $note, hint: "اكتب لنا ما لديك…", lines: 7)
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

/// A sheet with a title, its fields, and a save button that then says whether it arrived.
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
                    if outbox.sending {
                        ProgressView().controlSize(.large).frame(height: 46)
                        Text("جارٍ إرسال ملاحظتك…").font(.system(size: 17, weight: .bold))
                    } else if outbox.items.isEmpty {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 46)).foregroundColor(Theme.teal)
                        Text("وصلتنا ملاحظتك، شكراً لك").font(.system(size: 17, weight: .bold))
                    } else {
                        Image(systemName: "clock").font(.system(size: 46)).foregroundColor(Theme.orange)
                        Text("حُفظت ملاحظتك").font(.system(size: 17, weight: .bold))
                        Text("تعذّر إرسالها الآن. ستُرسل عندما تفتح التطبيق مع توفّر الإنترنت.").font(.system(size: 14)).foregroundColor(Theme.sub)
                    }
                    Button { dismiss() } label: { big("تم", filled: true) }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20).padding(.top, 20)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) { content() }.padding(.horizontal, 20).padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                Button { onSave(); withAnimation { saved = true } } label: { big("إرسال", filled: true) }
                    .disabled(!ready).opacity(ready ? 1 : 0.4)
                    .padding(.horizontal, 20).padding(.top, 12)
                Text("تصلنا ملاحظتك عبر نموذج Google، من دون اسمك أو بريدك الإلكتروني.")
                    .font(.system(size: 12)).foregroundColor(Theme.sub).padding(.top, 8).padding(.bottom, 12)
            }
        }
        .foregroundColor(Theme.ink)
        .readable()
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
