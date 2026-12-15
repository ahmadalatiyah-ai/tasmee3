import SwiftUI

/// «الحساب»: sign in or make an account, and once in, what can be done with it.
struct AccountView: View {
    @ObservedObject private var account = Account.shared
    @Environment(\.dismiss) private var dismiss
    @State private var new = false
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var note: String?
    @State private var deleting = false

    private var address: String { email.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("الحساب").font(.system(size: 22, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Text("تم").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.bg)
                        .padding(.horizontal, 18).frame(height: 38).background(Capsule().fill(Theme.ink))
                }
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let e = account.email { signedIn(e) } else { form }
                    if let problem { Text(problem).font(.system(size: 14)).foregroundColor(Theme.red) }
                    if let note { Text(note).font(.system(size: 14)).foregroundColor(Theme.teal) }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .foregroundColor(Theme.ink)
        .readable()
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .confirmationDialog("هل تريد حذف حسابك؟", isPresented: $deleting, titleVisibility: .visible) {
            Button("حذف الحساب", role: .destructive) { run { try await account.delete(); note = "حُذف الحساب." } }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("يُحذف الحساب وكل ما حُفظ فيه نهائياً، ويبقى ما على هذا الجهاز.") }
    }

    @ViewBuilder private var form: some View {
        Text("الحساب اختياري. يحفظ موضع قراءتك والكلمات التي أخطأت فيها والنصوص التي أضفتها، لتجدها على كل أجهزتك. ويرى مدير التطبيق بريدك وتاريخ آخر استخدام لك.")
            .font(.system(size: 14.5)).foregroundColor(Theme.soft).lineSpacing(3)
        button("المتابعة بحساب Google", filled: true) { if try await account.signInWithGoogle() { done() } }
        HStack(spacing: 12) {
            Rectangle().fill(Theme.line).frame(height: 1)
            Text("أو بالبريد الإلكتروني").font(.system(size: 12.5)).foregroundColor(Theme.sub).fixedSize()
            Rectangle().fill(Theme.line).frame(height: 1)
        }
        HStack(spacing: 6) {
            part("تسجيل الدخول", on: !new) { new = false }
            part("حساب جديد", on: new) { new = true }
        }
        .padding(6).background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
        field("البريد الإلكتروني") {
            TextField("", text: $email).keyboardType(.emailAddress).textContentType(.username)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        }
        field(new ? "كلمة المرور (٨ أحرف على الأقل)" : "كلمة المرور") {
            SecureField("", text: $password).textContentType(new ? .newPassword : .password)
                .submitLabel(.go).onSubmit { run(enter) }
        }
        button(new ? "إنشاء الحساب" : "دخول", filled: false, enter)
        if !new {
            Button { run {
                guard address.contains("@") else { throw Account.Problem(text: "اكتب بريدك في الخانة أعلاه، ثم اضغط «نسيت كلمة المرور؟».") }
                try await account.sendReset(address)
                note = "إذا كان لهذا البريد حساب، فستصلك رسالة لاختيار كلمة مرور جديدة. قد تصل إلى البريد غير المرغوب فيه."
            } } label: { Text("نسيت كلمة المرور؟").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.teal).frame(minHeight: 44) }
            .disabled(busy)
            Text("نسيت أي بريد استخدمت؟ ابحث في صناديق بريدك عن رسالة من «تسميع»؛ فهي تصل إلى البريد الذي سجّلت به.")
                .font(.system(size: 12.5)).foregroundColor(Theme.sub).lineSpacing(2)
        }
    }

    @ViewBuilder private func signedIn(_ e: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(e).font(.system(size: 16, weight: .semibold)).environment(\.layoutDirection, .leftToRight)
            Text(account.syncing ? "جارٍ الحفظ…" : account.syncFailed ? "لم يُحفظ آخر ما قرأت. سيُعاد الحفظ عند توفّر الإنترنت." : "تقدّمك محفوظ في حسابك.")
                .font(.system(size: 13)).foregroundColor(account.syncFailed && !account.syncing ? Theme.orange : Theme.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
        button("حفظ الآن", filled: false) { account.sync() }
        button("تسجيل الخروج", filled: false) { await account.signOut(); note = nil }
        Text("عند تسجيل الخروج يبقى تقدّمك على هذا الجهاز.").font(.system(size: 12.5)).foregroundColor(Theme.sub)
        Button { deleting = true } label: {
            Text("حذف الحساب").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.red).frame(minHeight: 44)
        }
        .disabled(busy)
    }

    private func enter() async throws {
        guard address.contains("@") else { throw Account.Problem(text: "تأكد من كتابة البريد الإلكتروني.") }
        guard !password.isEmpty else { throw Account.Problem(text: "اكتب كلمة المرور.") }
        if new {
            guard password.count >= 8 else { throw Account.Problem(text: "اختر كلمة مرور من ٨ أحرف على الأقل.") }
            try await account.signUp(address, password)
        } else { try await account.signIn(address, password) }
        done()
        if new { note = "أُنشئ حسابك، وأرسلنا رسالة تأكيد إلى بريدك. قد تصل إلى البريد غير المرغوب فيه." }
    }

    private func done() { password = ""; note = nil }

    private func run(_ what: @escaping () async throws -> Void) {
        problem = nil; note = nil; busy = true
        Task {
            do { try await what() } catch { problem = (error as? Account.Problem)?.text ?? "حدث خطأ. حاول مرة أخرى." }
            busy = false
        }
    }

    private func button(_ t: String, filled: Bool, _ what: @escaping () async throws -> Void) -> some View {
        Button { run(what) } label: {
            Text(t).font(.system(size: 15.5, weight: .bold)).foregroundColor(filled ? Theme.bg : Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(RoundedRectangle(cornerRadius: 16).fill(filled ? Theme.ink : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(filled ? Color.clear : Theme.line))
                .contentShape(Rectangle())
        }
        .disabled(busy).opacity(busy ? 0.5 : 1)
    }

    private func part(_ t: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button { action(); problem = nil; note = nil } label: {
            Text(t).font(.system(size: 14, weight: .semibold)).foregroundColor(on ? Theme.bg : Theme.soft)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 11).fill(on ? Theme.ink : Color.clear))
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func field<F: View>(_ title: String, @ViewBuilder _ f: () -> F) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub)
            f().font(.system(size: 16)).padding(.horizontal, 14).frame(height: 50)
                .environment(\.layoutDirection, .leftToRight)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                .accessibilityLabel(title)
        }
    }
}
