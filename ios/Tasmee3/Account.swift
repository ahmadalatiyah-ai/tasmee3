import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

/// Signing in, which is optional, and keeping the account's documents in step with the phone.
/// Firebase Authentication over plain HTTPS. The same as android/…/Account.kt.
@MainActor
final class Account: ObservableObject {
    static let shared = Account()

    private struct User: Codable { var uid: String, email: String, refresh: String }
    /// Already worded for the reader.
    struct Problem: Error { let text: String }

    @Published private var user: User?
    @Published private(set) var syncing = false
    @Published private(set) var syncFailed = false
    /// Grows when something arrived from the account, so the list is drawn again.
    @Published private(set) var arrived = 0

    private var token = ""
    private var tokenEnds = Date.distantPast
    private var again = false
    private let web = WebSignIn()

    var email: String? { user?.email }

    private init() { user = Keychain.read().flatMap { try? JSONDecoder().decode(User.self, from: $0) } }

    // MARK: signing in

    func signIn(_ email: String, _ password: String) async throws {
        try await enter("accounts:signInWithPassword", ["email": email, "password": password])
    }

    func signUp(_ email: String, _ password: String) async throws {
        try await enter("accounts:signUp", ["email": email, "password": password])
        // Proves the address is theirs, and leaves a message they can find it by later.
        _ = try? await ask("accounts:sendOobCode", ["requestType": "VERIFY_EMAIL", "idToken": token])
    }

    func sendReset(_ email: String) async throws {
        _ = try await ask("accounts:sendOobCode", ["requestType": "PASSWORD_RESET", "email": email])
    }

    /// False when the reader closed Google's page.
    func signInWithGoogle() async throws -> Bool {
        guard let id = try await web.googleToken() else { return false }
        try await enter("accounts:signInWithIdp", ["postBody": "id_token=\(id)&providerId=google.com", "requestUri": "http://localhost", "returnIdpCredential": false])
        return true
    }

    private func enter(_ what: String, _ body: [String: Any]) async throws {
        let a = try await ask(what, body.merging(["returnSecureToken": true]) { x, _ in x })
        guard let uid = a["localId"] as? String, let id = a["idToken"] as? String, let refresh = a["refreshToken"] as? String else { throw Self.unknown }
        hold(id, a["expiresIn"])
        keep(User(uid: uid, email: a["email"] as? String ?? "", refresh: refresh))
        sync()
    }

    /// What is on the phone stays on it.
    func signOut() async {
        await settle()
        leave()
    }

    /// Deletes the account and all it holds; what is on the phone stays on it.
    func delete() async throws {
        guard let u = user else { return }
        let id = try await idToken()
        // Firebase deletes an account only shortly after signing in: checked before anything goes.
        guard Date().timeIntervalSince1970 - signedInAt(id) < 240 else {
            throw Problem(text: "لحماية حسابك، سجّل الخروج ثم ادخل من جديد، وبعدها احذف الحساب مباشرةً.")
        }
        await settle()
        for name in [ProgressDoc.name, TextsDoc.name] {
            guard let (_, code) = await Cloud.send("DELETE", "users/\(u.uid)/data/\(name)", token: id), code == 200 else { throw Self.offline }
        }
        guard let (_, code) = await Cloud.send("DELETE", "accounts/\(u.uid)", token: id), code == 200 else { throw Self.offline }
        _ = try await ask("accounts:delete", ["idToken": id])
        leave()
        SyncState.forget()
    }

    private func leave() {
        user = nil; token = ""; tokenEnds = .distantPast; syncFailed = false
        Keychain.write(nil)
        UserDefaults.standard.removeObject(forKey: Self.seenKey)
    }

    private func keep(_ u: User) {
        user = u
        Keychain.write(try? JSONEncoder().encode(u))
    }

    private func hold(_ id: String, _ seconds: Any?) {
        token = id
        tokenEnds = Date().addingTimeInterval((Double("\(seconds ?? "")") ?? 3600) - 120)
    }

    private func idToken() async throws -> String {
        if Date() < tokenEnds { return token }
        guard var u = user, let url = Cloud.auth("securetoken.googleapis.com/v1/token") else { throw Self.unknown }
        do {
            let a = try await post(url, ["grant_type": "refresh_token", "refresh_token": u.refresh])
            guard let id = a["id_token"] as? String else { throw Self.unknown }
            hold(id, a["expires_in"])
            if let r = a["refresh_token"] as? String, r != u.refresh { u.refresh = r; keep(u) }
            return id
        } catch let c as Code {
            // The account was deleted or its password changed elsewhere.
            // A deleted account shares nothing any more: what is here stays, whoever signs in next.
            if c.code == "USER_NOT_FOUND" { SyncState.forget() }
            if ["TOKEN_EXPIRED", "USER_NOT_FOUND", "USER_DISABLED", "INVALID_REFRESH_TOKEN"].contains(c.code) { leave() }
            throw Self.problem(c)
        }
    }

    private func signedInAt(_ jwt: String) -> Double {
        let part = jwt.split(separator: ".").dropFirst().first.map(String.init) ?? ""
        let b = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let d = Data(base64Encoded: b + String(repeating: "=", count: (4 - b.count % 4) % 4)) ?? Data()
        return ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["auth_time"] as? Double ?? 0
    }

    // MARK: asking Firebase

    private struct Code: Error { let code: String }

    private func ask(_ what: String, _ body: [String: Any]) async throws -> [String: Any] {
        guard let url = Cloud.auth("identitytoolkit.googleapis.com/v1/\(what)") else { throw Self.unknown }
        do { return try await post(url, body) } catch let c as Code { throw Self.problem(c) }
    }

    private func post(_ url: URL, _ body: [String: Any]) async throws -> [String: Any] {
        var q = URLRequest(url: url, timeoutInterval: 20)
        q.httpMethod = "POST"
        q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // The language of the messages Firebase sends.
        q.setValue("ar", forHTTPHeaderField: "X-Firebase-Locale")
        q.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (d, r) = try? await URLSession.shared.data(for: q) else { throw Self.offline }
        let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        guard (r as? HTTPURLResponse)?.statusCode == 200 else {
            let m = (o["error"] as? [String: Any])?["message"] as? String ?? ""
            throw Code(code: m.components(separatedBy: " ").first ?? "")
        }
        return o
    }

    private static let offline = Problem(text: "تعذّر الاتصال. تأكد من الإنترنت ثم حاول مرة أخرى.")
    private static let unknown = Problem(text: "حدث خطأ. حاول مرة أخرى.")
    private static func problem(_ c: Code) -> Problem {
        switch c.code {
        case "EMAIL_EXISTS": return Problem(text: "يوجد حساب بهذا البريد. اختر «تسجيل الدخول».")
        case "INVALID_LOGIN_CREDENTIALS", "INVALID_PASSWORD", "EMAIL_NOT_FOUND":
            return Problem(text: "البريد أو كلمة المرور غير صحيحة. وإن كنت قد سجّلت بحساب Google فاستخدم زر Google.")
        case "INVALID_EMAIL", "MISSING_EMAIL": return Problem(text: "تأكد من كتابة البريد الإلكتروني.")
        case "WEAK_PASSWORD": return Problem(text: "اختر كلمة مرور من ٨ أحرف على الأقل.")
        case "TOO_MANY_ATTEMPTS_TRY_LATER": return Problem(text: "محاولات كثيرة. انتظر قليلاً ثم حاول مرة أخرى.")
        case "USER_DISABLED": return Problem(text: "هذا الحساب موقوف.")
        case "CREDENTIAL_TOO_OLD_LOGIN_AGAIN", "TOKEN_EXPIRED", "INVALID_ID_TOKEN", "USER_NOT_FOUND", "INVALID_REFRESH_TOKEN":
            return Problem(text: "انتهت مدة الدخول. سجّل الدخول من جديد.")
        default: return unknown
        }
    }

    // MARK: keeping in step

    /// Safe to call at any time; does nothing when signed out.
    func sync() {
        guard user != nil else { return }
        if syncing { again = true; return }
        syncing = true
        // Lets it finish when the app is being left.
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(bg) }
        Task {
            repeat {
                again = false
                syncFailed = !(await run())
            } while again && user != nil
            syncing = false
            UIApplication.shared.endBackgroundTask(bg)
        }
    }

    /// Waits for what is left to send.
    private func settle() async {
        sync()
        while syncing { try? await Task.sleep(nanoseconds: 100_000_000) }
    }

    private func run() async -> Bool {
        guard let uid = user?.uid else { return true }
        if let s = SyncState.load(), s.uid != uid { s.removeFromPhone(); SyncState.forget(); arrived += 1 }
        let a = await step(ProgressDoc.self, uid, \.progress)
        let b = await step(TextsDoc.self, uid, \.texts)
        await tellSeen(uid)
        return a && b
    }

    private static let seenKey = "accountSeen"

    /// Lets the control panel (admin/) list the accounts and when each was last used; at most every 6 hours.
    private func tellSeen(_ uid: String) async {
        let now = Self.now
        guard user?.uid == uid, abs(now - UserDefaults.standard.integer(forKey: Self.seenKey)) > 6 * 3_600_000,
              let id = try? await idToken(),
              let u = (try? await ask("accounts:lookup", ["idToken": id]))?["users"] as? [[String: Any]], let me = u.first,
              let email = me["email"] as? String, let created = Int("\(me["createdAt"] ?? "")") else { return }
        let by = ((me["providerUserInfo"] as? [[String: Any]]) ?? []).compactMap { $0["providerId"] as? String }.sorted().joined(separator: " ")
        guard await Cloud.put("accounts/\(uid)", ["email": email, "by": by, "app": "iOS", "created": created, "seen": now], token: id), user?.uid == uid else { return }
        UserDefaults.standard.set(now, forKey: Self.seenKey)
    }

    private func step<D: SyncDoc>(_: D.Type, _ uid: String, _ at: WritableKeyPath<SyncState, D?>) async -> Bool {
        let path = "users/\(uid)/data/\(D.name)"
        for _ in 0..<4 {
            guard let id = try? await idToken(), let (data, code) = await Cloud.send("GET", path, token: id), code == 200 || code == 404 else { return false }
            var account = D(), version: String?
            if code == 200 {
                // Unreadable (a later app's, say): left alone rather than written over.
                guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let f = o["fields"] as? [String: Any],
                      let j = (f["json"] as? [String: Any])?["stringValue"] as? String,
                      let d = try? JSONDecoder().decode(D.self, from: Data(j.utf8)) else { return false }
                account = d
                version = o["updateTime"] as? String
            }
            guard user?.uid == uid else { return true }
            // From here to the save nothing else runs, so nothing the reader does is lost.
            var state = SyncState.load() ?? SyncState(uid: uid)
            let now = Self.now
            let mine = D.local(known: state[keyPath: at], now: now)
            let both = mine.merged(with: account, now: now)
            if both != account {
                guard let j = try? JSONEncoder().encode(both),
                      let c = await Cloud.write(path, String(decoding: j, as: UTF8.self), version: version, token: id) else { return false }
                // Another phone wrote in between: look again.
                if c == 400 || c == 404 || c == 409 || c == 412 { continue }
                guard c == 200, user?.uid == uid else { return false }
            }
            // What changed here while it was being sent goes next time.
            state = SyncState.load() ?? state
            var late = D.local(known: state[keyPath: at], now: now)
            if late != mine {
                again = true
                if state[keyPath: at] == nil { continue }
                late = D.local(known: state[keyPath: at], now: max(Self.now, now + 1))
            }
            let result = late.merged(with: both, now: Self.now)
            if D.local(known: result, now: .max) != result { result.save(); arrived += 1 }
            state[keyPath: at] = both
            state.save()
            return true
        }
        return false
    }

    private static var now: Int { Int(Date().timeIntervalSince1970 * 1000) }
}

/// The signed-in account, out of reach of backups and other apps.
private enum Keychain {
    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.ahmad.tasmee3.account", kSecAttrAccount: "user"]

    static func read() -> Data? {
        var out: CFTypeRef?
        let q = item.merging([kSecReturnData: true]) { x, _ in x }
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    static func write(_ d: Data?) {
        SecItemDelete(item as CFDictionary)
        guard let d else { return }
        SecItemAdd(item.merging([kSecValueData: d, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { x, _ in x } as CFDictionary, nil)
    }
}

/// Google's own sign-in page, opened over the app; the app never sees the password.
@MainActor
private final class WebSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private static let client = "733908844460-0kcfhtvc0s6so80nl4433mn0u6ont2im"
    private static let scheme = "com.googleusercontent.apps." + client
    private var page: ASWebAuthenticationSession?

    /// Nil when the reader closed the page.
    func googleToken() async throws -> String? {
        let secret = Self.random(), state = Self.random()
        let back = Self.scheme + ":/oauth2redirect"
        var u = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        u.queryItems = [
            .init(name: "client_id", value: Self.client + ".apps.googleusercontent.com"), .init(name: "redirect_uri", value: back),
            .init(name: "response_type", value: "code"), .init(name: "scope", value: "openid email"), .init(name: "state", value: state),
            .init(name: "code_challenge", value: Self.url64(Data(SHA256.hash(data: Data(secret.utf8))))), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "hl", value: "ar"), .init(name: "prompt", value: "select_account"),
        ]
        let answer: URL? = try await withCheckedThrowingContinuation { c in
            let p = ASWebAuthenticationSession(url: u.url!, callbackURLScheme: Self.scheme) { url, error in
                if let url { c.resume(returning: url) }
                else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { c.resume(returning: nil) }
                else { c.resume(throwing: Self.failed) }
            }
            p.presentationContextProvider = self
            page = p
            p.start()
        }
        page = nil
        guard let answer else { return nil }
        let items = URLComponents(url: answer, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func item(_ n: String) -> String? { items.first { $0.name == n }?.value }
        if item("error") == "access_denied" { return nil }
        guard item("state") == state, let code = item("code") else { throw Self.failed }

        var q = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!, timeoutInterval: 20)
        q.httpMethod = "POST"
        q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        q.httpBody = try? JSONSerialization.data(withJSONObject: ["client_id": Self.client + ".apps.googleusercontent.com", "code": code,
                                                                  "code_verifier": secret, "grant_type": "authorization_code", "redirect_uri": back])
        guard let (d, _) = try? await URLSession.shared.data(for: q),
              let id = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["id_token"] as? String else { throw Self.failed }
        return id
    }

    private static let failed = Account.Problem(text: "تعذّر الدخول بحساب Google. تأكد من الإنترنت ثم حاول مرة أخرى.")
    private static func random() -> String { url64(Data((0..<32).map { _ in UInt8.random(in: 0...255) })) }
    private static func url64(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
    }
}
