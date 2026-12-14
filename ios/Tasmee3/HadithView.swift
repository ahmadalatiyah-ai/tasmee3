import SwiftUI

/// Short narrations to learn by heart, from hadith.json: kept word for word as in the books
/// named in `src`. The Android app reads the same file.
struct Hadith: Codable, Identifiable {
    let title: String, by: String, text: String, src: String
    var id: String { title }
    var item: TextItem { TextItem(cat: "الروايات", title: title, lines: [text]) }
}

enum Hadiths {
    /// Why to learn forty: shown above the list, with its own source.
    struct Top: Codable { let by: String, text: String, src: String }
    private struct File: Codable { let top: Top, items: [Hadith] }
    private static let file = Bundle.main.url(forResource: "hadith", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(File.self, from: $0) }
    static var top: Top? { file?.top }
    static var all: [Hadith] { file?.items ?? [] }
}

/// «الروايات»: how many are known by heart, and the list. Reciting one to its end without
/// uncovering it makes it known.
struct HadithView: View {
    let refresh: Int
    let onOpen: (Hadith) -> Void

    private let all = Hadiths.all

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Logo(size: 38)
                Text("الروايات").font(Theme.text(32, bold: true))
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 8)
            ScrollView {
                LazyVStack(spacing: 12) {
                    card
                    ForEach(all) { h in row(h) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
                .id(refresh)
            }
        }
    }

    private var card: some View {
        let known = all.filter { Progress.done($0.title) }.count
        return VStack(alignment: .leading, spacing: 10) {
            if let t = Hadiths.top {
                Text(t.by).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.onTealSoft)
                Text(t.text).font(Theme.text(21)).lineSpacing(4).foregroundColor(Theme.onTeal)
                Text(t.src).font(.system(size: 12)).foregroundColor(Theme.onTealSoft)
            }
            HStack(spacing: 10) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule().fill(Color(hex: 0x5FC2A6)).frame(width: g.size.width * Double(known) / Double(max(1, all.count)))
                    }
                }
                .frame(height: 5)
                Text("حفظت \(arNum(known)) من \(arNum(all.count))").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.onTeal)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Theme.tealCard.overlay(Ornament()))
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }

    private func row(_ h: Hadith) -> some View {
        Button { onOpen(h) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(h.by).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.teal)
                    Spacer(minLength: 8)
                    if Progress.done(h.title) {
                        Text("حفظتها ✓").font(.system(size: 12.5, weight: .semibold)).foregroundColor(Theme.gold)
                    }
                }
                Text(h.text).font(Theme.text(22)).lineSpacing(4).foregroundColor(Theme.ink)
                    .multilineTextAlignment(.leading)
                Text(h.src).font(.system(size: 12)).foregroundColor(Theme.sub).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
            .contentShape(Rectangle())
        }
        .accessibilityHint("افتحها للتسميع")
    }
}
