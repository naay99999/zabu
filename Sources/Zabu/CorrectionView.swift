import SwiftUI
import ZabuCore

struct CorrectionView: View {
    let model: AppModel
    let close: () -> Void
    private let original: String
    private let replacements: [Correction]
    @State private var edited: String
    @State private var rejected: Set<String> = []

    init(model: AppModel, close: @escaping () -> Void) {
        self.model = model
        self.close = close
        original = model.controller.lastTranscript ?? ""
        replacements = model.controller.lastReplacements
        _edited = State(initialValue: original)
    }

    var body: some View {
        let corrections = CorrectionFinder.find(original: original, edited: edited)
        VStack(alignment: .leading, spacing: 12) {
            Text("แก้คำที่ผิด แล้วเลือกว่าจะให้ Zabu จำคำไหน")
            TextEditor(text: $edited).font(.body).frame(height: 110).border(.separator)
            ForEach(corrections, id: \.heard) { correction in
                Toggle("\(correction.heard) → \(correction.wanted)", isOn: Binding(
                    get: { !rejected.contains(correction.heard) },
                    set: { on in if on { rejected.remove(correction.heard) } else { rejected.insert(correction.heard) } }))
            }
            HStack {
                Button("คัดลอกข้อความที่แก้") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(edited, forType: .string)
                }
                Spacer()
                Button("ยกเลิก", action: close).keyboardShortcut(.cancelAction)
                Button("จำคำเหล่านี้") {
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
}
