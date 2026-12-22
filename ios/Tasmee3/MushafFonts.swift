import CoreText
import SwiftUI

/// The printed Madina mushaf's own letters: the King Fahd Complex's fonts, one per page, in which
/// every word is a glyph drawn as it stands on that page. A page's font (about 135 KB) is fetched
/// when its text is opened as pages, and kept; until it is there the page is drawn in the app's font.
final class MushafFonts: ObservableObject {
    static let shared = MushafFonts()
    /// Pages whose font is registered and can be drawn with.
    @Published private(set) var ready: Set<Int> = []
    private var asked: Set<Int> = []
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
        let file = dir.appendingPathComponent("p\(page).ttf")
        if register(file) { ready.insert(page); return }
        guard let url = URL(string: "https://verses.quran.foundation/fonts/quran/hafs/v1/ttf/p\(page).ttf") else { return }
        URLSession.shared.downloadTask(with: url) { [weak self] tmp, resp, _ in
            guard let self else { return }
            var ok = false
            if let tmp, (resp as? HTTPURLResponse)?.statusCode == 200 {
                try? FileManager.default.removeItem(at: file)
                ok = (try? FileManager.default.moveItem(at: tmp, to: file)) != nil && self.register(file)
                // (Not a font after all: not kept, and asked for again another time.)
                if !ok { try? FileManager.default.removeItem(at: file) }
            }
            DispatchQueue.main.async { if ok { self.ready.insert(page) } else { self.asked.remove(page) } }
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
