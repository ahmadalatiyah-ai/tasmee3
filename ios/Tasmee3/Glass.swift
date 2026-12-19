import SwiftUI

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
    /// Plain holder: the offset changes every frame and must not redraw the list.
    private final class Mark { var y: CGFloat? }
    @State private var mark = Mark()

    func body(content: Content) -> some View {
        content.background(GeometryReader { g in
            let y = g.frame(in: .global).minY
            Color.clear
                .onAppear { mark.y = y }
                .onChange(of: y) { y in
                    guard let last = mark.y else { mark.y = y; return }
                    // A finger's worth of travel, so a tremble does not flip it.
                    guard abs(y - last) > 14 else { return }
                    mark.y = y
                    let small = y < last
                    if BarState.shared.compact != small {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { BarState.shared.compact = small }
                    }
                }
        })
    }
}
