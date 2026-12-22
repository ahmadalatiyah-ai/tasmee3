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

    /// Put on a list's content: the bottom bar grows small as the list goes down and comes back as it goes up.
    func shrinksBar() -> some View { modifier(ScrollWatch()) }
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
