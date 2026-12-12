import SwiftUI

/// «أضف نصاً»: paste a text, give it a title and a category, and start reading it.
struct AddTextView: View {
    let cats: [String]
    let taken: Set<String>
    let onAdd: (TextItem) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var cat = "نصوصي"
    @State private var body_ = ""
    @FocusState private var focus: Bool

    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var segs: [String] { UserTexts.segments(body_) }
    private var titleTaken: Bool { taken.contains(cleanTitle) }
    private var wordTotal: Int { segs.reduce(0) { $0 + AR.wordCount($1) } }
    private var ready: Bool { !cleanTitle.isEmpty && !titleTaken && wordTotal > 0 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("أضف نصاً").font(.system(size: 22, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.soft)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Theme.raised))
                }
                .accessibilityLabel("إغلاق")
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    field("العنوان") {
                        TextField("", text: $title, prompt: Text("مثل: الخطبة الفدكية").foregroundColor(Color(hex: 0x5C6866)))
                            .font(.system(size: 16))
                            .padding(.horizontal, 14).frame(height: 50)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(titleTaken ? Theme.red : Theme.line))
                        if titleTaken {
                            Text("فيه نص بهالعنوان، اختر عنوان ثاني").font(.system(size: 12.5)).foregroundColor(Theme.red)
                        }
                    }

                    field("التصنيف") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(cats, id: \.self) { c in
                                    Button { cat = c } label: {
                                        Text(c).font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(cat == c ? Theme.bg : Theme.soft)
                                            .padding(.horizontal, 15).frame(height: 38)
                                            .background(
                                                RoundedRectangle(cornerRadius: 19).fill(cat == c ? Theme.ink : Theme.card)
                                                    .overlay(RoundedRectangle(cornerRadius: 19).stroke(cat == c ? Color.clear : Theme.line))
                                            )
                                    }
                                    .accessibilityAddTraits(cat == c ? .isSelected : [])
                                }
                            }
                        }
                    }

                    field("النص") {
                        ZStack(alignment: .topLeading) {
                            if body_.isEmpty {
                                Text("الصق النص هنا. كل سطر مقطع، وإذا لصقته كتلة وحدة يتقسّم تلقائياً عند الفواصل.")
                                    .font(.system(size: 15)).foregroundColor(Color(hex: 0x5C6866))
                                    .padding(.horizontal, 18).padding(.vertical, 16)
                                    .allowsHitTesting(false)
                            }
                            TextEditor(text: $body_)
                                .focused($focus)
                                .font(Theme.text(20))
                                .scrollContentBackground(.hidden)
                                .padding(10)
                                .frame(minHeight: 240)
                        }
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
                        if !segs.isEmpty && wordTotal == 0 {
                            Text("ما فيه كلمات عربية في النص").font(.system(size: 12.5)).foregroundColor(Theme.red)
                        } else if !segs.isEmpty {
                            Text("\(arNum(segs.count)) مقطع · \(arNum(wordTotal)) كلمة")
                                .font(.system(size: 12.5)).foregroundColor(Theme.sub)
                        }
                    }

                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle").foregroundColor(Color(hex: 0xE9C46A))
                        Text("راجع النص من مصدر موثوق قبل التسميع. تقدر تحط الكلمات الاختيارية بين [ ].")
                            .font(.system(size: 13)).foregroundColor(Color(hex: 0xB8A47A))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x231E14)))
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)

            HStack(spacing: 10) {
                Button {
                    onAdd(TextItem(cat: cat, title: cleanTitle, lines: segs))
                    dismiss()
                } label: {
                    Text("استخدم النص").font(.system(size: 15, weight: .bold))
                        .foregroundColor(Theme.bg)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.ink))
                }
                .disabled(!ready)
                .opacity(ready ? 1 : 0.4)
                .layoutPriority(1)
                Button { dismiss() } label: {
                    Text("إلغاء").font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.ink)
                        .frame(width: 110, height: 52)
                        .background(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0x1C2629)).frame(height: 1) }
        }
        .foregroundColor(Theme.ink)
        .background(Theme.bg.ignoresSafeArea())
        .environment(\.layoutDirection, .rightToLeft)
        .preferredColorScheme(.dark)
    }

    private func field<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.sub)
            content()
        }
    }
}
