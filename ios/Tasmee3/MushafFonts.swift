import CoreText
import Network
import SwiftUI

/// The printed Madina mushaf's own letters: the King Fahd Complex's fonts, one per page, in which
/// every word is a glyph drawn as it stands on that page. A page's font (about 135 KB) is fetched
/// when its text is opened as pages, and the rest one by one behind it (`fetchRest`), and kept; until it is there the page is drawn in the app's font.
final class MushafFonts: ObservableObject {
    static let shared = MushafFonts()
    /// Pages whose font is registered and can be drawn with.
    @Published private(set) var ready: Set<Int> = []
    private var asked: Set<Int> = []
    /// The page asked for last: the rest are fetched from it outwards.
    private var near = 1
    private var fetchingRest = false
    private let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("qcf")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static func name(_ page: Int) -> String { String(format: "QCF_P%03d", page) }

    /// The fonts of these pages that are on the device, ready before they are drawn: a page drawn first
    /// in the app's font and then in its own was seen to change under the reader's eyes.
    func load(_ pages: [Int]) {
        let got = pages.filter { !ready.contains($0) && register(dir.appendingPathComponent("p\($0).ttf")) }
        if !got.isEmpty { asked.formUnion(got); ready.formUnion(got) }
    }

    /// Asks for a page's font: from the device if it was fetched before, else from the network.
    func want(_ page: Int) {
        guard page >= 1, page <= 604, !asked.contains(page) else { return }
        asked.insert(page)
        near = page
        defer { fetchRest() }
        if register(file(page)) { ready.insert(page); return }
        fetch(page, anyNetwork: true) { ok in
            if ok, self.register(self.file(page)) { self.ready.insert(page) } else { self.asked.remove(page) }
        }
    }

    static let mobileKey = "mushafOnMobile"
    /// What the reader answered to fetching them all (90 MB) on mobile data; nil before being asked.
    var onMobile: Bool? {
        get { UserDefaults.standard.object(forKey: Self.mobileKey) as? Bool }
        set { UserDefaults.standard.set(newValue, forKey: Self.mobileKey); fetchRest() }
    }

    /// The Qur'an was entered: its pages begin to come, and on mobile data `ask` is called first, once.
    func enter(ask: @escaping () -> Void) {
        guard onMobile == nil, next != nil else { return fetchRest() }
        let net = NWPathMonitor()
        net.pathUpdateHandler = { path in
            net.cancel()
            if path.status == .satisfied, path.isExpensive || path.isConstrained { ask() } else { self.fetchRest() }
        }
        net.start(queue: .main)
    }

    /// The nearest page that is not on the device.
    private var next: Int? {
        let have = Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
        return (1...604).filter { !asked.contains($0) && !have.contains("p\($0).ttf") }.min { abs($0 - near) < abs($1 - near) }
    }

    /// Fetches every page not on the device yet, one at a time. A failure ends it; the next call goes on
    /// from there. They are registered only when drawn.
    private func fetchRest() {
        guard !fetchingRest, let page = next else { return }
        fetchingRest = true
        fetch(page, anyNetwork: onMobile == true) { ok in
            self.fetchingRest = false
            if ok { self.fetchRest() }
        }
    }

    private func file(_ page: Int) -> URL { dir.appendingPathComponent("p\(page).ttf") }

    /// Puts a page's font on the device; `done` is called on the main queue.
    private func fetch(_ page: Int, anyNetwork: Bool, done: @escaping (Bool) -> Void) {
        guard let url = URL(string: "https://verses.quran.foundation/fonts/quran/hafs/v1/ttf/p\(page).ttf") else { return done(false) }
        var ask = URLRequest(url: url)
        ask.allowsExpensiveNetworkAccess = anyNetwork
        ask.allowsConstrainedNetworkAccess = anyNetwork
        let file = file(page)
        URLSession.shared.downloadTask(with: ask) { tmp, resp, _ in
            var ok = false
            // (A page of a network's sign-in in place of the font is not kept.)
            if let tmp, (resp as? HTTPURLResponse)?.statusCode == 200, CTFontManagerCreateFontDescriptorsFromURL(tmp as CFURL) != nil {
                // Fetched twice at once (wanted while the rest came): either copy is as good.
                ok = (try? FileManager.default.moveItem(at: tmp, to: file)) != nil || FileManager.default.fileExists(atPath: file.path)
            }
            DispatchQueue.main.async { done(ok) }
        }.resume()
    }

    private func register(_ file: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: file.path) else { return false }
        var err: Unmanaged<CFError>?
        if CTFontManagerRegisterFontsForURL(file as CFURL, .process, &err) { return true }
        // Registered already (the screen was opened before in this run) is as good.
        return (err?.takeRetainedValue()).map { CFErrorGetCode($0) == CTFontManagerError.alreadyRegistered.rawValue } ?? false
    }
}

/// On mobile data: whether the mushaf's pages may come now. (Not the system's alert, whose text starts at the left.)
struct MushafOffer: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // (Large text scrolls; the buttons stay in sight.)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: "arrow.down.circle").font(.ui(30)).foregroundColor(Theme.teal)
                    Text("تنزيل صفحات المصحف").font(.ui(21, weight: .bold)).foregroundColor(Theme.ink)
                    Text("أنت على بيانات الجوال، وحجم صفحات المصحف المطبوع نحو ٩٠ ميغابايت. تُنزَّل مرة واحدة، ويمكنك القراءة أثناء ذلك.")
                        .font(.ui(15)).foregroundColor(Theme.soft).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { answer(true) } label: {
                Text("نزّلها الآن").font(.ui(16, weight: .bold)).foregroundColor(Theme.onTeal)
                    .frame(maxWidth: .infinity, minHeight: 52).background(RoundedRectangle(cornerRadius: 16).fill(Theme.tealButton))
            }
            Button { answer(false) } label: {
                Text("على الواي فاي فقط").font(.ui(15, weight: .semibold)).foregroundColor(Theme.sub)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(24)
        .background(Theme.sheet.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func answer(_ yes: Bool) { MushafFonts.shared.onMobile = yes; dismiss() }
}
