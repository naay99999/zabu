import SwiftUI
import ZabuCore

struct CorrectionView: View {
    let model: AppModel
    let close: () -> Void
    private let original: String
    private let replacements: [Correction]
    @State private var edited: String
    /// What the user ticked or unticked, by heard form.
    @State private var chosen: [String: Bool] = [:]

    init(model: AppModel, original: String, edited: String? = nil, replacements: [Correction], close: @escaping () -> Void) {
        self.model = model
        self.close = close
        self.original = original
        self.replacements = replacements
        _edited = State(initialValue: edited ?? original)
    }

    /// An ordinary word that would change in every sentence takes a decision.
    static func isChosenAtFirst(_ correction: Correction, replacements: [Correction]) -> Bool {
        !scopes(of: correction, replacements).contains(.everywhereThoughOrdinary)
    }

    private static func scopes(of correction: Correction, _ replacements: [Correction]) -> [CodeContext.Scope] {
        UserSettings.asHeard(correction, replacements: replacements).map { CodeContext.scope(heard: $0.heard, term: $0.wanted) }
    }

    private func isChosen(_ correction: Correction) -> Bool {
        chosen[correction.heard] ?? Self.isChosenAtFirst(correction, replacements: replacements)
    }

    private func note(_ correction: Correction) -> String? {
        let scopes = Self.scopes(of: correction, replacements)
        if scopes.contains(.everywhereThoughOrdinary) { return L("คำนี้เป็นคำไทยทั่วไป จะถูกเปลี่ยนทุกครั้ง", "This is an ordinary Thai word and will change every time") }
        return scopes.contains(.aboutCode) ? L("แก้เฉพาะเมื่อเข้ากับคำรอบข้าง", "Only where the words around it fit") : nil
    }

    var body: some View {
        let corrections = CorrectionFinder.find(original: original, edited: edited)
        VStack(alignment: .leading, spacing: 12) {
            Text(L("แก้คำที่ผิด แล้วซาบูจะจำไว้", "Correct the wrong words, and Zabu remembers them"))
            TextEditor(text: $edited).font(.body).frame(height: 110).border(.separator)
            if !corrections.isEmpty {
                ZabuBanner(.writing) {
                    Text(corrections.count == 1 ? L("ให้ซาบูจำคำนี้", "Teach Zabu this word") : L("ให้ซาบูจำคำเหล่านี้", "Teach Zabu these words")).font(.headline)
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
                Button(L("คัดลอกข้อความที่แก้", "Copy corrected text")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(edited, forType: .string)
                }
                Spacer()
                Button(L("ยกเลิก", "Cancel"), action: close).keyboardShortcut(.cancelAction)
                Button(corrections.count > 1 ? L("จำคำเหล่านี้", "Remember these") : L("จำคำนี้", "Remember this")) {
                    model.update { settings in
                        for correction in corrections where isChosen(correction) {
                            settings.learn(correction, replacements: replacements)
                        }
                    }
                    close()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!corrections.contains(where: isChosen))
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func choices(_ corrections: [Correction]) -> some View {
        let joiner = L("เป็น", "→")
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(corrections, id: \.heard) { correction in
                Toggle(isOn: Binding(
                    get: { isChosen(correction) }, set: { chosen[correction.heard] = $0 })
                ) {
                    Text("\(Text(correction.heard).strikethrough().foregroundStyle(.secondary)) \(joiner) \(Text(correction.wanted).bold())")
                    if let note = note(correction) { Text(note) }
                }
                .accessibilityLabel(L("จำ \(correction.heard) เป็น \(correction.wanted)", "Remember \(correction.heard) as \(correction.wanted)"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
