import SwiftUI
import UIKit

/// Lays subviews out in wrapping lines from the leading edge.
/// SwiftUI mirrors custom layouts under `.rightToLeft`, so with the app's RTL environment
/// the words start at the right edge. Placing them from the right by hand here would be
/// mirrored a second time and come out left-to-right.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 12
    /// Each line in the middle, unstretched: the half of a verse.
    var centered = false
    /// The words are one whole line, already chosen: never wrapped, and stretched to both edges.
    var full = false

    /// Each word's size, measured once per layout pass instead of twice.
    func makeCache(subviews: Subviews) -> [CGSize] { subviews.map { $0.sizeThatFits(.unspecified) } }
    func updateCache(_ cache: inout [CGSize], subviews: Subviews) { cache = makeCache(subviews: subviews) }

    /// Widest extra gap used to stretch a full line to both edges.
    private let maxStretch: CGFloat = 26

    private func rows(_ sizes: [CGSize], width: CGFloat) -> [Range<Int>] {
        var out: [Range<Int>] = [], start = 0, x: CGFloat = 0
        if full { return sizes.isEmpty ? [] : [0..<sizes.count] }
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
            if !centered && (n < all.count - 1 || full) && r.count > 1 {
                let gaps = CGFloat(r.count - 1)
                let used = cache[r].reduce(CGFloat(0)) { $0 + $1.width } + spacing * gaps
                // (A line measured a hair too long is drawn a little closer.)
                gap += min((full ? bounds.width - used : max(bounds.width - used, 0)) / gaps, maxStretch)
            }
            var x = bounds.minX
            if centered { x += max(bounds.width - cache[r].reduce(CGFloat(0)) { $0 + $1.width } - spacing * CGFloat(r.count - 1), 0) / 2 }
            for i in r {
                subviews[i].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(cache[i]))
                x += cache[i].width + gap
            }
            y += (cache[r].map(\.height).max() ?? 0) + lineSpacing
        }
    }
}

/// Which word is the cursor, and its frame in the scroll view's visible coordinate space.
struct CursorFrame: Equatable { let word: Int; let rect: CGRect }
struct CursorFrameKey: PreferenceKey {
    static var defaultValue: CursorFrame? = nil
    static func reduce(value: inout CursorFrame?, nextValue: () -> CursorFrame?) {
        if let n = nextValue() { value = n }
    }
}

/// Where each segment on screen starts (its first word's top, in the scroll view's space).
struct PoemSideKey: PreferenceKey {
    static var defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

struct SegTopKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Plain holder so frame updates while scrolling don't re-render the whole text.
final class ScrollTracker {
    var cursorFrame: CursorFrame?
    var segTops: [Int: CGFloat] = [:]
    /// A mushaf line's width at size 100, by row and font.
    var lineWidths: [String: CGFloat] = [:]
    /// The first word the reader was looking at when the layout was last changed, and how far down the screen it was (0...1).
    var kept: Int?
    var keptAt: CGFloat = 0
    /// Where the text is in the window.
    var frame = CGRect.zero
    /// The cursor the screen last followed.
    var followed = 0
    var viewportHeight: CGFloat = 0
}


/// The ayah's number in a round ornamented sign, in the ink of the text, as in printed mushafs.
/// Where a segment starts, lines joined or apart: its number small and faint, never read.
struct SegMark: View {
    let n: Int
    var body: some View {
        Text(arNum(n))
            .font(.ui(11, weight: .semibold))
            .foregroundColor(Theme.faint)
            .baselineOffset(10)
            .accessibilityHidden(true)
    }
}

struct AyahMark: View {
    let n: Int
    let size: CGFloat
    var body: some View {
        let d = (size * 1.18).rounded()
        ZStack {
            AyahRing().stroke(Theme.ink.opacity(0.8), lineWidth: max(0.9, size / 30))
            Text(arNum(n))
                .font(Theme.text(size * (n >= 100 ? 0.4 : 0.5), bold: true, fixed: true))
                .foregroundColor(Theme.ink)
                .fixedSize()
                .offset(y: size * 0.03)
        }
        .frame(width: d, height: d)
        .frame(height: (size * 1.7).rounded())
        .accessibilityElement()
        .accessibilityLabel("الآية \(arNum(n))")
    }
}

/// Two rings, with small loops above and below and dots at the sides.
struct AyahRing: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2 * 0.8
        p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        let r2 = r * 0.8
        p.addEllipse(in: CGRect(x: c.x - r2, y: c.y - r2, width: 2 * r2, height: 2 * r2))
        let l = r * 0.22
        for dy in [-1.0, 1.0] {
            let y = c.y + dy * (r + l * 0.55)
            p.addEllipse(in: CGRect(x: c.x - l * 1.3, y: y - l * 0.7, width: l * 1.2, height: l * 1.4))
            p.addEllipse(in: CGRect(x: c.x + l * 0.1, y: y - l * 0.7, width: l * 1.2, height: l * 1.4))
        }
        for dx in [-1.0, 1.0] {
            let x = c.x + dx * (r + l * 0.5)
            p.addEllipse(in: CGRect(x: x - l * 0.3, y: c.y - l * 0.3, width: l * 0.6, height: l * 0.6))
        }
        return p
    }
}

/// The name of a surah where it begins inside a juz'.
/// An instruction or narration above a line (see TextItem.notes): small and grey, never read.
struct LineNote: View {
    let text: String
    var body: some View {
        Text(verbatim: text)
            .font(Theme.text(15))
            .foregroundColor(Theme.sub)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
    }
}

struct SurahHead: View {
    let title: String
    /// In the mushaf's pages: the name in a band across the page, a frame within a frame with
    /// a medallion at each end, as printed mushafs head a surah.
    var framed = false
    var body: some View {
        if framed {
            HStack(spacing: 10) {
                medallion
                Text(verbatim: title).font(Theme.text(19, bold: true)).foregroundColor(Theme.ink)
                    .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
                medallion
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 4).stroke(Theme.ink.opacity(0.75), lineWidth: 1).padding(3))
            .background(Rectangle().stroke(Theme.ink.opacity(0.75), lineWidth: 1.6))
            .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityAddTraits(.isHeader)
        } else {
        Text(verbatim: title)
            .font(Theme.text(22, bold: true))
            .foregroundColor(Theme.teal)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).stroke(Theme.gold.opacity(0.6), lineWidth: 1.2))
            .padding(.top, 6)
        }
    }
    private var medallion: some View {
        ZStack {
            Circle().stroke(Theme.ink.opacity(0.75), lineWidth: 1)
            Image(systemName: "seal").font(.ui(13)).foregroundColor(Theme.ink.opacity(0.75))
        }
        .frame(width: 26, height: 26)
    }
}

extension View {
    /// Reports where this word stands, when it is the first of its segment.
    @ViewBuilder func segTop(_ id: Int?) -> some View {
        if let id {
            background(GeometryReader { g in
                Color.clear.preference(key: SegTopKey.self, value: [id: g.frame(in: .named("scroll")).minY])
            })
        } else { self }
    }
}
