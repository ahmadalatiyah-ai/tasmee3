import SwiftUI

/// «الحساب»: sign in or make an account, and once in, what can be done with it.
struct AccountView: View {
    @ObservedObject private var account = Account.shared
    @Environment(\.dismiss) private var dismiss
    @State private var new = false
    @State private var email = ""
    @State private var password = ""
    /// Written again for a new account: what is typed isn't seen.
    @State private var repeated = ""
    @FocusState private var onRepeat: Bool
    @State private var busy = false
    @State private var problem: String?
    @State private var note: String?
    @State private var deleting = false
    @State private var typed = ""

    private var address: String { email.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("الحساب").font(.ui(22, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Text("تم").font(.ui(15, weight: .semibold)).foregroundColor(Theme.bg)
                        .padding(.horizontal, 18).frame(height: 38).background(Capsule().fill(Theme.ink))
                }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let e = account.email { signedIn(e) } else { form }
                    if let problem { Text(problem).font(.ui(14)).foregroundColor(Theme.red) }
                    if let note { Text(note).font(.ui(14)).foregroundColor(Theme.teal) }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .foregroundColor(Theme.ink)
        .readable()
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .alert("هل تريد حذف حسابك؟", isPresented: $deleting) {
            TextField("حذف", text: $typed)
            Button("حذف الحساب", role: .destructive) { run {
                guard typed.trimmingCharacters(in: .whitespaces) == "حذف" else { throw Account.Problem(text: "لم يُحذف الحساب. اكتب كلمة «حذف» لتأكيد حذفه.") }
                 try await account.delete(); note = "حُذف الحساب." } }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("يُحذف الحساب وكل ما حُفظ فيه نهائياً، ويبقى ما على هذا الجهاز. للتأكيد، اكتب كلمة «حذف».") }
    }

    @ViewBuilder private var form: some View {
        Text("الحساب اختياري. يحفظ تقدّمك ومفضلتك والكلمات التي أخطأت فيها والنصوص التي أضفتها، لتجدها على كل أجهزتك. ويرى مدير التطبيق بريدك وتاريخ آخر استخدام لك.")
            .font(.ui(14.5)).foregroundColor(Theme.soft).lineSpacing(3)
        button("المتابعة بحساب Google", filled: true) { if try await account.signInWithGoogle() { done() } }
        HStack(spacing: 12) {
            Rectangle().fill(Theme.line).frame(height: 1)
            Text("أو بالبريد الإلكتروني").font(.ui(12.5)).foregroundColor(Theme.sub).fixedSize()
            Rectangle().fill(Theme.line).frame(height: 1)
        }
        GlassSwitch(options: [(false, "تسجيل الدخول"), (true, "حساب جديد")], value: new) { new = $0; problem = nil; note = nil }
        field("البريد الإلكتروني") {
            TextField("", text: $email).keyboardType(.emailAddress).textContentType(.username)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        }
        field(new ? "كلمة المرور (٨ أحرف على الأقل)" : "كلمة المرور") {
            SecureField("", text: $password).textContentType(new ? .newPassword : .password)
                .submitLabel(new ? .next : .go).onSubmit { if new { onRepeat = true } else { run(enter) } }
        }
        if new {
            field("أعد كتابة كلمة المرور") {
                SecureField("", text: $repeated).textContentType(.newPassword).focused($onRepeat)
                    .submitLabel(.go).onSubmit { run(enter) }
            }
        }
        button(new ? "إنشاء الحساب" : "دخول", filled: false, enter)
        if !new {
            Button { run {
                guard address.contains("@") else { throw Account.Problem(text: "اكتب بريدك في الخانة أعلاه، ثم اضغط «نسيت كلمة المرور؟».") }
                try await account.sendReset(address)
                note = "إذا كان لهذا البريد حساب، فستصلك رسالة لاختيار كلمة مرور جديدة. قد تصل إلى البريد غير المرغوب فيه."
            } } label: { Text("نسيت كلمة المرور؟").font(.ui(15, weight: .semibold)).foregroundColor(Theme.teal).frame(minHeight: 44) }
            .disabled(busy)
            Text("نسيت أي بريد استخدمت؟ ابحث في صناديق بريدك عن رسالة من «تسميع»؛ فهي تصل إلى البريد الذي سجّلت به.")
                .font(.ui(12.5)).foregroundColor(Theme.sub).lineSpacing(2)
        }
    }

    @ViewBuilder private func signedIn(_ e: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(e).font(.ui(16, weight: .semibold)).environment(\.layoutDirection, .leftToRight)
            Text(account.syncing ? "جارٍ الحفظ…" : account.syncFailed ? "لم يُحفظ آخر ما قرأت. سيُعاد الحفظ عند توفّر الإنترنت." : "تقدّمك محفوظ في حسابك.")
                .font(.ui(13)).foregroundColor(account.syncFailed && !account.syncing ? Theme.orange : Theme.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
        button("حفظ الآن", filled: false) { account.sync() }
        button("تسجيل الخروج", filled: false) { await account.signOut(); note = nil }
        Text("عند تسجيل الخروج يبقى تقدّمك على هذا الجهاز.").font(.ui(12.5)).foregroundColor(Theme.sub)
        Button { typed = ""; deleting = true } label: {
            Text("حذف الحساب").font(.ui(15, weight: .semibold)).foregroundColor(Theme.red).frame(minHeight: 44)
        }
        .disabled(busy)
    }

    private func enter() async throws {
        guard address.contains("@") else { throw Account.Problem(text: "تأكد من كتابة البريد الإلكتروني.") }
        guard !password.isEmpty else { throw Account.Problem(text: "اكتب كلمة المرور.") }
        if new {
            guard password.count >= 8 else { throw Account.Problem(text: "اختر كلمة مرور من ٨ أحرف على الأقل.") }
            guard password == repeated else { throw Account.Problem(text: "كلمتا المرور غير متطابقتين. أعد كتابتهما.") }
            try await account.signUp(address, password)
        } else { try await account.signIn(address, password) }
        done()
        if new { note = "أُنشئ حسابك، وأرسلنا رسالة تأكيد إلى بريدك. قد تصل إلى البريد غير المرغوب فيه." }
    }

    private func done() { password = ""; repeated = ""; note = nil }

    private func run(_ what: @escaping () async throws -> Void) {
        problem = nil; note = nil; busy = true
        Task {
            do { try await what() } catch { problem = (error as? Account.Problem)?.text ?? "حدث خطأ. حاول مرة أخرى." }
            busy = false
        }
    }

    private func button(_ t: String, filled: Bool, _ what: @escaping () async throws -> Void) -> some View {
        Button { run(what) } label: {
            Text(t).font(.ui(15.5, weight: .bold)).foregroundColor(filled ? Theme.bg : Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(RoundedRectangle(cornerRadius: 16).fill(filled ? Theme.ink : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(filled ? Color.clear : Theme.line))
                .contentShape(Rectangle())
        }
        .disabled(busy).opacity(busy ? 0.5 : 1)
    }

    private func field<F: View>(_ title: String, @ViewBuilder _ f: () -> F) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.ui(13, weight: .semibold)).foregroundColor(Theme.sub)
            f().font(.ui(16)).padding(.horizontal, 14).frame(height: 50)
                .environment(\.layoutDirection, .leftToRight)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                .accessibilityLabel(title)
        }
    }
}
