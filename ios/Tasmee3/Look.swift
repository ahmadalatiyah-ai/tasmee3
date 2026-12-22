import SwiftUI
import UIKit

/// «المظهر»: follow the phone, or always light or dark.
enum Look: String, CaseIterable {
    case auto, light, dark
    static let key = "appearance"

    var label: String { self == .auto ? "تلقائي" : self == .light ? "فاتح" : "داكن" }
    static var saved: Look { Look(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .auto }

    /// Set on the window, so sheets already open change too.
    func apply() {
        let style: UIUserInterfaceStyle = self == .auto ? .unspecified : self == .light ? .light : .dark
        for scene in UIApplication.shared.connectedScenes {
            (scene as? UIWindowScene)?.windows.forEach { $0.overrideUserInterfaceStyle = style }
        }
    }
}

// MARK: logo

/// Eight-pointed star: two squares, one turned 45°.
struct StarShape: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), outer = min(r.width, r.height) / 2
        // Where the two squares' sides cross.
        let inner = outer * cos(.pi / 4) / cos(.pi / 8)
        var p = Path()
        for i in 0..<16 {
            let a = CGFloat(i) * .pi / 8, d = i % 2 == 0 ? outer : inner
            let pt = CGPoint(x: c.x + d * cos(a), y: c.y + d * sin(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

/// The app's mark: a voice inside the star. `drawn` and `voice` go 0…1 for the opening.
struct Logo: View {
    var size: CGFloat
    var drawn: CGFloat = 1
    var voice: CGFloat = 1
    var star = Theme.gold
    var bars = Theme.teal
    static let heights: [CGFloat] = [0.16, 0.30, 0.44, 0.30, 0.16]

    var body: some View {
        ZStack {
            StarShape().trim(from: 0, to: drawn)
                .stroke(star, style: StrokeStyle(lineWidth: size * 0.045, lineCap: .round, lineJoin: .round))
                .padding(size * 0.04)
            HStack(spacing: size * 0.045) {
                ForEach(0..<5, id: \.self) { i in
                    Capsule().fill(bars)
                        .frame(width: size * 0.06, height: size * (0.06 + (Self.heights[i] - 0.06) * voice))
                        .opacity(voice == 0 ? 0 : 1)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The opening: the star is drawn, the voice rises in it, then the app shows through.
struct Opening: View {
    let onDone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var drawn: CGFloat = 0
    @State private var voice: CGFloat = 0
    @State private var name = false
    @State private var out = false

    var body: some View {
        ZStack {
            Theme.splash.ignoresSafeArea()
            VStack(spacing: 18) {
                Logo(size: 132, drawn: drawn, voice: voice, star: Color(hex: 0xE9C46A), bars: Color(hex: 0x7FD8BE))
                Text("تسميع").font(Theme.text(40, bold: true, fixed: true)).foregroundColor(Color(hex: 0xF3F0E8))
                    .opacity(name ? 1 : 0).offset(y: name ? 0 : 10)
            }
            .scaleEffect(out ? 1.12 : 1)
        }
        .opacity(out ? 0 : 1)
        .onAppear {
            if still { drawn = 1; voice = 1; name = true } else {
                withAnimation(.easeInOut(duration: 0.65)) { drawn = 1 }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.5).delay(0.4)) { voice = 1 }
                withAnimation(.easeOut(duration: 0.4).delay(0.55)) { name = true }
            }
            withAnimation(.easeIn(duration: 0.3).delay(1.35)) { out = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.7, execute: onDone)
        }
    }
}

/// Faint stars behind a card.
struct Ornament: View {
    var body: some View {
        Canvas { g, size in
            let s: CGFloat = 46
            for row in 0...Int(size.height / s) + 1 {
                for col in 0...Int(size.width / s) + 1 {
                    let r = CGRect(x: CGFloat(col) * s - s / 2, y: CGFloat(row) * s - s / 2, width: s, height: s)
                    g.stroke(StarShape().path(in: r), with: .color(.white.opacity(0.06)), lineWidth: 1)
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

// MARK: titles

/// A title with «صلى الله عليه وآله وسلم» and «عليه السلام» written small, one word over the
/// other, as in print. (The ready-made ﷺ character leaves out «وآله».)
struct TitleText: View {
    let title: String
    let size: CGFloat
    var bold = false
    /// Set for the interface font; otherwise Amiri.
    var ui: Font.Weight?

    init(_ title: String, _ size: CGFloat, bold: Bool = false, ui: Font.Weight? = nil) {
        self.title = title; self.size = size; self.bold = bold; self.ui = ui
    }

    private static let phrases: [(String, [String])] = [
        ("صلى الله عليه وآله وسلم", ["صلى الله عليه", "وآله وسلم"]),
        ("عليه السلام", ["عليه", "السلام"]),
        ("عليها السلام", ["عليها", "السلام"]),
        ("عليهم السلام", ["عليهم", "السلام"]),
    ]

    /// The title cut at its honorifics; those come as two lines.
    static func parts(_ s: String) -> [[String]] {
        for (p, lines) in phrases {
            guard let r = s.range(of: p) else { continue }
            let a = s[..<r.lowerBound].trimmingCharacters(in: .whitespaces), b = s[r.upperBound...].trimmingCharacters(in: .whitespaces)
            return (a.isEmpty ? [] : parts(a)) + [lines] + (b.isEmpty ? [] : parts(b))
        }
        return [[s]]
    }

    var body: some View {
        // A name must not be cut short: a long title is written smaller instead.
        ViewThatFits(in: .horizontal) {
            row(size)
            row(size * 0.88)
            row(size * 0.76)
            row(size * 0.66)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }

    private func row(_ size: CGFloat) -> some View {
        let font = ui.map { Font.ui(size, weight: $0) } ?? Theme.text(size, bold: bold)
        let small = size * (ui == nil ? 0.46 : 0.53)
        return HStack(spacing: size * 0.2) {
            ForEach(Array(Self.parts(title).enumerated()), id: \.offset) { _, p in
                if p.count == 1 {
                    Text(p[0]).font(font).lineLimit(1)
                } else {
                    VStack(spacing: 0) {
                        ForEach(p, id: \.self) { Text($0).font(Theme.text(small, bold: true)).fixedSize().frame(height: small * Font.grown * 1.09) }
                    }
                    .opacity(0.85)
                }
            }
        }
    }
}
