import SwiftUI

/// What the control panel sets for the apps without a new version (published/config, written by
/// admin/admin.js): {v, at, notice: {text, until}?, sections: [Section]?, hijri?, occasions?, doors: {groups, moved}?, userTexts?}. Kept on the phone, so
/// it holds offline. The same as android/…/core/Config.kt.
enum Config {
    struct Notice: Codable, Equatable {
        let text: String
        /// Milliseconds since 1970; shown until then. Nil: until it is taken down.
        var until: Double? = nil
    }
    struct File: Decodable {
        let v: Int
        var notice: Notice? = nil
        var sections: [Sections.Section]? = nil
        /// Days the Hijri date is moved from Umm al-Qura, set each month once the crescent is sighted.
        var hijri: Int? = nil
        /// The occasions of the year, in place of the app's own (occasions.json).
        var occasions: [Occasion]? = nil
        /// False: «نصوصي» and adding a text of one's own are hidden.
        var userTexts: Bool? = nil
        /// The doors of the narrations as the panel arranged them.
        var doors: Doors? = nil
    }
    struct Doors: Decodable {
        struct Group: Decodable { let name: String; let cats: [String] }
        /// In place of the app's own groups (hadithGroups.json).
        var groups: [Group]? = nil
        /// Narrations moved to another door: title → door.
        var moved: [String: String]? = nil
    }

    private static let key = "config.json"

    static var current: File? {
        guard let s = UserDefaults.standard.string(forKey: key) else { return nil }
        return try? JSONDecoder().decode(File.self, from: Data(s.utf8))
    }

    /// The panel's message, while it lasts and unless the reader closed this one.
    static func notice(now: Date = Date()) -> Notice? {
        guard let n = current?.notice, !n.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if let u = n.until, now.timeIntervalSince1970 * 1000 > u { return nil }
        if UserDefaults.standard.string(forKey: "noticeClosed") == n.text { return nil }
        return n
    }

    static func close(_ n: Notice) { UserDefaults.standard.set(n.text, forKey: "noticeClosed") }

    /// Fetches the config; true when it changed.
    static func update() async -> Bool {
        guard let json = await Cloud.text("published/config", "json"),
              let new = try? JSONDecoder().decode(File.self, from: Data(json.utf8)) else { return false }
        if new.v == current?.v { return false }
        UserDefaults.standard.set(json, forKey: key)
        return true
    }
}

/// The panel's message at the top of the home screen; it can be closed.
struct NoticeCard: View {
    let notice: Config.Notice
    let onClose: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "megaphone.fill").font(.system(size: 15)).foregroundColor(Theme.teal).padding(.top, 2)
            Text(notice.text).font(.system(size: 15)).foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundColor(Theme.sub)
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel("إغلاق الرسالة")
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.tealBg))
        .padding(.horizontal, 20)
    }
}
