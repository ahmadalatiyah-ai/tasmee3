import SwiftUI
import UIKit

/// A narration as a picture to share: in the app's own look, the same in light and dark, sized
/// 1080 × 1350 for Instagram and WhatsApp. The Android app draws the same card in ShareCard.kt.
struct ShareCard: View {
    let h: Hadith

    private static let gold = Color(hex: 0xE9C46A), ink = Color(hex: 0xF3F0E8), soft = Color(hex: 0xB8D9CF)

    /// Shorter narrations are written larger.
    private var size: CGFloat {
        let n = h.text.split(separator: " ").count
        return n <= 12 ? 31 : n <= 20 ? 27 : n <= 30 ? 24 : 21
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            Text(verbatim: h.by).font(.system(size: 15, weight: .semibold)).foregroundColor(Self.gold)
                .multilineTextAlignment(.center)
            Text(verbatim: h.text).font(Theme.text(size, fixed: true)).lineSpacing(size * 0.3).foregroundColor(Self.ink)
                .multilineTextAlignment(.center).minimumScaleFactor(0.6)
                .padding(.top, 18)
            Capsule().fill(Self.gold.opacity(0.6)).frame(width: 36, height: 2).padding(.top, 20)
            Text(verbatim: h.src).font(.system(size: 11)).foregroundColor(Self.soft).multilineTextAlignment(.center)
                .padding(.top, 12)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Logo(size: 30, star: Self.gold, bars: Color(hex: 0x7FD8BE))
                Text("تسميع").font(Theme.text(21, bold: true, fixed: true)).foregroundColor(Self.ink)
            }
        }
        .padding(.horizontal, 34)
        .padding(.top, 40)
        .padding(.bottom, 30)
        .frame(width: 360, height: 450)
        .background(LinearGradient(colors: [Color(hex: 0x1B4038), Color(hex: 0x0E1416)], startPoint: .top, endPoint: .bottom))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Self.gold.opacity(0.45), lineWidth: 1).padding(12))
        .environment(\.layoutDirection, .rightToLeft)
    }

    @MainActor static func image(_ h: Hadith) -> UIImage? {
        let r = ImageRenderer(content: ShareCard(h: h))
        r.scale = 3
        return r.uiImage
    }
}

/// The picture of a narration, waiting in the share sheet.
struct SharedPicture: Identifiable {
    let id = UUID()
    let image: UIImage

    @MainActor init?(_ h: Hadith) {
        guard let i = ShareCard.image(h) else { return nil }
        image = i
    }
}

/// The system's share sheet: Instagram, WhatsApp, saving to Photos, and the rest.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
