import SwiftUI
import UIKit

/// Lays subviews out in wrapping lines from the leading edge.
/// SwiftUI mirrors custom layouts under `.rightToLeft`, so with the app's RTL environment
/// the words start at the right edge. Placing them from the right by hand here would be
/// mirrored a second time and come out left-to-right.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 12

    /// Each word's size, measured once per layout pass instead of twice.
    func makeCache(subviews: Subviews) -> [CGSize] { subviews.map { $0.sizeThatFits(.unspecified) } }
    func updateCache(_ cache: inout [CGSize], subviews: Subviews) { cache = makeCache(subviews: subviews) }

    /// Widest extra gap used to stretch a full line to both edges.
    private let maxStretch: CGFloat = 26

    private func rows(_ sizes: [CGSize], width: CGFloat) -> [Range<Int>] {
        var out: [Range<Int>] = [], start = 0, x: CGFloat = 0
        for (i, s) in sizes.enumerated() {
            if i > start && x + s.width > width { out.append(start..<i); start = i; x = 0 }
            x += s.width + spacing
        }
        if start < sizes.count { out.append(start..<sizes.count) }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) -> CGSize {
        let width = proposal.width ?? 320
        let r = rows(cache, width: width)
        let h = r.reduce(CGFloat(0)) { $0 + (cache[$1].map(\.height).max() ?? 0) }
        return CGSize(width: width, height: h + lineSpacing * CGFloat(max(r.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout [CGSize]) {
        var y = bounds.minY
        let all = rows(cache, width: bounds.width)
        for (n, r) in all.enumerated() {
            var gap = spacing
            // Like a printed page: every line but the last reaches both edges.
            if n < all.count - 1 && r.count > 1 {
                let gaps = CGFloat(r.count - 1)
                let used = cache[r].reduce(CGFloat(0)) { $0 + $1.width } + spacing * gaps
                gap += min(max(bounds.width - used, 0) / gaps, maxStretch)
            }
            var x = bounds.minX
            for i in r {
                subviews[i].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(cache[i]))
                x += cache[i].width + gap
            }
            y += (cache[r].map(\.height).max() ?? 0) + lineSpacing
        }
    }
}

/// Frame of the cursor word, in the scroll view's visible coordinate space.
struct CursorFrameKey: PreferenceKey {
    static var defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        if let n = nextValue() { value = n }
    }
}

/// Plain holder so frame updates while scrolling don't re-render the whole text.
final class ScrollTracker {
    var cursorFrame: CGRect?
    var viewportHeight: CGFloat = 0
}


/// The end-of-ayah sign with its number, as printed in the mushaf (Amiri draws U+06DD
/// around the digits that follow it).
struct AyahMark: View {
    let n: Int
    let size: CGFloat
    var body: some View {
        Text("\u{06DD}" + arNum(n))
            .font(Theme.text(size))
            .foregroundColor(Theme.gold)
            .fixedSize()
            .frame(height: (size * 1.7).rounded())
            .accessibilityLabel("الآية \(arNum(n))")
    }
}

/// The name of a surah where it begins inside a juz'.
struct SurahHead: View {
    let title: String
    var body: some View {
        Text(title)
            .font(Theme.text(22, bold: true))
            .foregroundColor(Theme.teal)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).stroke(Theme.gold.opacity(0.6), lineWidth: 1.2))
            .padding(.top, 6)
    }
}
