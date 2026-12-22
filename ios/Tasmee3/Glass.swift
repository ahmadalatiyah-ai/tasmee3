import SwiftUI
import UIKit

extension View {
    /// The floating bars' surface: the system's glass where there is one (iOS 26), a blurred sheet before it.
    @ViewBuilder func glass<S: Shape>(_ shape: S) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(shape.fill(.ultraThinMaterial))
                .overlay(shape.stroke(Theme.line.opacity(0.6), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.14), radius: 14, y: 5)
        }
    }

    /// On a search field: its text starts at the right. (UIKit starts it at the left, the app's bundle being in no
    /// right-to-left language, and in a right-to-left view `.trailing` is the left too: so the field alone is laid left to right.)
    func startsRight() -> some View { multilineTextAlignment(.trailing).environment(\.layoutDirection, .leftToRight) }

    /// On a list: bars floating over its top, which it passes under.
    func floatingTop<B: View>(@ViewBuilder _ bars: () -> B) -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 8) { bars() }
                .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 12)
                // The list fades out under the title instead of being cut there.
                .background(alignment: .top) {
                    LinearGradient(colors: [Theme.bg, Theme.bg.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 22).allowsHitTesting(false)
                }
        }
    }

    /// Put on a list's content: the bottom bar grows small as the list goes down and comes back as it goes up.
    func shrinksBar() -> some View { modifier(ScrollWatch()) }
}

/// The app's bars of choices, all of one look: a glass capsule whose soft mark slides to what is chosen.
/// This one holds a row of `GlassTab`s and slides under the finger when it is longer than the screen.
struct GlassTabs<C: View>: View {
    @ViewBuilder let tabs: () -> C
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 2) { tabs() }.padding(5) }
            .clipShape(Capsule())
            .glass(Capsule())
    }
}

struct GlassTab<L: View>: View {
    let on: Bool
    /// The bar's own namespace, in which its mark slides.
    let bar: Namespace.ID
    var height: CGFloat = 40
    let action: () -> Void
    @ViewBuilder let label: () -> L

    var body: some View {
        Button { withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { action() } } label: {
            HStack(spacing: 5) { label() }
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(on ? Theme.teal : Theme.soft)
                .padding(.horizontal, 15)
                .frame(height: height)
                .background { if on { Capsule().fill(Theme.teal.opacity(0.14)).matchedGeometryEffect(id: "mark", in: bar) } }
                .contentShape(Capsule())
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A few choices side by side, sharing the width.
struct GlassSwitch<T: Hashable>: View {
    let options: [(T, String)]
    let value: T
    /// Inside a card, which is a surface already: a plain ground in place of the glass.
    var inCard = false
    let pick: (T) -> Void
    @Namespace private var bar

    var body: some View {
        let row = HStack(spacing: 2) {
            ForEach(options, id: \.0) { v, label in
                let on = value == v
                Button { withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { pick(v) } } label: {
                    Text(label).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundColor(on ? Theme.teal : Theme.soft)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background { if on { Capsule().fill(Theme.teal.opacity(0.14)).matchedGeometryEffect(id: "mark", in: bar) } }
                        .contentShape(Capsule())
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(5)
        if inCard { row.background(Capsule().fill(Theme.bg).overlay(Capsule().stroke(Theme.line, lineWidth: 0.5))) } else { row.glass(Capsule()) }
    }
}

struct GlassSearch: View {
    let hint: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(Theme.sub)
            TextField("", text: $text, prompt: Text(hint).foregroundColor(Theme.sub))
                .startsRight().submitLabel(.search)
                .foregroundColor(Theme.ink)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(Theme.sub) }
                    .accessibilityLabel("مسح البحث")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .glass(Capsule())
    }
}

/// Whether the bottom bar is small now; the lists say so as they scroll.
final class BarState: ObservableObject {
    static let shared = BarState()
    @Published var compact = false
}

/// Draws the bottom bar, and is the only view that is drawn again when its size changes.
struct BarShell<Content: View>: View {
    @ObservedObject private var bar = BarState.shared
    @ViewBuilder let content: (Bool) -> Content
    var body: some View { content(bar.compact) }
}

private struct ScrollWatch: ViewModifier {
    func body(content: Content) -> some View { content.background(PanWatch().frame(width: 0, height: 0)) }
}

/// Follows the finger on the list it sits in, not where the list is: a long list moves by itself
/// as its rows are measured, and reading that flipped the bar back and forth and made the list
/// stutter. It listens to the scroll view's own pan (a gesture of SwiftUI's on top stopped the scrolling).
private struct PanWatch: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView {
        private weak var watched: UIScrollView?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, watched == nil else { return }
            var v = superview
            while let s = v, !(s is UIScrollView) { v = s.superview }
            guard let scroll = v as? UIScrollView else { return }
            watched = scroll
            scroll.panGestureRecognizer.addTarget(self, action: #selector(pan(_:)))
        }

        @objc private func pan(_ g: UIPanGestureRecognizer) {
            let dy = g.translation(in: g.view).y
            // A finger's worth of travel, so a tremble does not flip it.
            guard abs(dy) > 24 else { return }
            let small = dy < 0
            if BarState.shared.compact != small {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { BarState.shared.compact = small }
            }
        }
    }
}
