import SwiftUI
import ZabuCore

struct CorrectionView: View {
    let model: AppModel
    let close: () -> Void
    private let original: String
    private let replacements: [Correction]
    @State private var edited: String
    @State private var rejected: Set<String> = []

    init(model: AppModel, original: String, edited: String? = nil, replacements: [Correction], close: @escaping () -> Void) {
        self.model = model
        self.close = close
        self.original = original
        self.replacements = replacements
        _edited = State(initialValue: edited ?? original)
    }

    var body: some View {
        let corrections = CorrectionFinder.find(original: original, edited: edited)
        VStack(alignment: .leading, spacing: 12) {
            Text("แก้คำที่ผิด แล้วซาบูจะจำไว้")
            TextEditor(text: $edited).font(.body).frame(height: 110).border(.separator)
            if !corrections.isEmpty {
                ZabuBanner(.writing) {
                    Text(corrections.count == 1 ? "ให้ซาบูจำคำนี้" : "ให้ซาบูจำคำเหล่านี้").font(.headline)
                    ViewThatFits(in: .vertical) {
                        choices(corrections)
                        ScrollView { choices(corrections) }
                    }
                    .frame(maxHeight: 150)
                }
                .padding(14)
                .background(ZabuTint().clipShape(.rect(cornerRadius: 10)))
            }
            HStack {
                Button("คัดลอกข้อความที่แก้") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(edited, forType: .string)
                }
                Spacer()
                Button("ยกเลิก", action: close).keyboardShortcut(.cancelAction)
                Button(corrections.count > 1 ? "จำคำเหล่านี้" : "จำคำนี้") {
                    model.update { settings in
                        for correction in corrections where !rejected.contains(correction.heard) {
                            settings.learn(correction, replacements: replacements)
                        }
                    }
                    close()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(corrections.allSatisfy { rejected.contains($0.heard) })
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func choices(_ corrections: [Correction]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(corrections, id: \.heard) { correction in
                Toggle(isOn: Binding(
                    get: { !rejected.contains(correction.heard) },
                    set: { on in if on { rejected.remove(correction.heard) } else { rejected.insert(correction.heard) } })
                ) {
                    Text("\(Text(correction.heard).strikethrough().foregroundStyle(.secondary)) เป็น \(Text(correction.wanted).bold())")
                }
                .accessibilityLabel("จำ \(correction.heard) เป็น \(correction.wanted)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
