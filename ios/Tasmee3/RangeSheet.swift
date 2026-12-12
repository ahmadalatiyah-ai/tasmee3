import SwiftUI

/// «النطاق والتقدم»: read only some segments, pick up where you stopped, or start over.
struct RangeSheet: View {
    let item: TextItem
    let savedPos: Int
    let total: Int
    @Binding var highlightWeak: Bool
    let onRange: (Int, Int) -> Void
    let onTest: (ClosedRange<Int>) -> Void
    let onResume: () -> Void
    let onFull: () -> Void
    let onClear: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var from = 0
    @State private var to = 0
    @State private var confirmClear = false

    init(item: TextItem, savedPos: Int, total: Int, current: (Int, Int)?, highlightWeak: Binding<Bool>,
         onRange: @escaping (Int, Int) -> Void, onTest: @escaping (ClosedRange<Int>) -> Void, onResume: @escaping () -> Void,
         onFull: @escaping () -> Void, onClear: @escaping () -> Void) {
        self.item = item; self.savedPos = savedPos; self.total = total
        self._highlightWeak = highlightWeak
        self.onRange = onRange; self.onTest = onTest; self.onResume = onResume; self.onFull = onFull; self.onClear = onClear
        _from = State(initialValue: current?.0 ?? 0)
        _to = State(initialValue: current?.1 ?? max(0, item.lines.count - 1))
    }

    private func label(_ i: Int) -> String {
        let start = AR.stripDiacritics(item.lines[i])
            .replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
            .split(separator: " ").prefix(3).joined(separator: " ")
        return "\(arNum(i + 1)) — \(start)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("النطاق والتقدم").font(.system(size: 20, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.soft)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color(hex: 0x1C2629)))
                }
                .accessibilityLabel("إغلاق")
            }

            VStack(spacing: 10) {
                segPicker("من مقطع", $from)
                segPicker("إلى مقطع", $to)
            }
            Text(savedPos > 0
                 ? "وقفت عند الكلمة \(arNum(savedPos)) من \(arNum(total)) · النص فيه \(arNum(item.lines.count)) مقطعاً"
                 : "النص فيه \(arNum(item.lines.count)) مقطعاً")
                .font(.system(size: 13)).foregroundColor(Theme.sub)

            Toggle(isOn: $highlightWeak) {
                HStack(spacing: 6) {
                    Text("تظليل الكلمات الضعيفة")
                    Text("بالأصفر").padding(.horizontal, 6)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0x4A3F1C)))
                        .foregroundColor(Color(hex: 0xF4D98B))
                }
                .font(.system(size: 14.5))
            }
            .tint(Color(hex: 0xE9C46A))
            .padding(.horizontal, 14).frame(minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.bg))

            HStack(spacing: 8) {
                Button {
                    onRange(min(from, to), max(from, to)); dismiss()
                } label: {
                    Text("ابدأ النطاق").font(.system(size: 16, weight: .bold))
                        .foregroundColor(Theme.bg)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.ink))
                }
                Button {
                    onTest(min(from, to)...max(from, to)); dismiss()
                } label: {
                    Text("اختبرني فيه").font(.system(size: 16, weight: .bold))
                        .foregroundColor(Color(hex: 0xF3F0E8))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x1D463E)))
                }
            }

            HStack(spacing: 8) {
                outline("من حيث وقفت", enabled: savedPos > 0) { onResume(); dismiss() }
                outline("النص كامل") { onFull(); dismiss() }
                outline("مسح التقدم", danger: true) { confirmClear = true }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .foregroundColor(Theme.ink)
        .background(Color(hex: 0x131B1E).ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .confirmationDialog("تمسح المكان اللي وقفت عنده في «\(item.title)»؟", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("مسح التقدم", role: .destructive) { onClear(); dismiss() }
            Button("إلغاء", role: .cancel) {}
        }
    }

    private func segPicker(_ title: String, _ value: Binding<Int>) -> some View {
        HStack {
            Text(title).font(.system(size: 15))
            Spacer()
            Picker(title, selection: value) {
                ForEach(item.lines.indices, id: \.self) { i in Text(label(i)).lineLimit(1).tag(i) }
            }
            .pickerStyle(.menu)
            .tint(Theme.ink)
        }
        .padding(.horizontal, 14).frame(minHeight: 50)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.bg))
    }

    private func outline(_ t: String, enabled: Bool = true, danger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 14, weight: .semibold))
                .foregroundColor(danger ? Theme.red : Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 14).stroke(danger ? Color(hex: 0x5A2422) : Theme.line))
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}
