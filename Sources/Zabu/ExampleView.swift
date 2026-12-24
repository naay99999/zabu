import SwiftUI
import ZabuCore

/// Corrects what the AI made of a dictation, and keeps it as an example for the next ones.
struct ExampleView: View {
    let model: AppModel
    let entry: HistoryEntry
    let mode: RewriteMode
    let close: () -> Void
    @State private var edited: String

    init(model: AppModel, entry: HistoryEntry, edited: String? = nil, close: @escaping () -> Void) {
        self.model = model
        self.entry = entry
        self.mode = entry.mode ?? .prompt
        self.close = close
        _edited = State(initialValue: edited ?? entry.text)
    }

    /// Why the text cannot be an example. Nil when it can.
    static func problem(spoken: String, result: String, edited: String) -> String? {
        let edited = edited.trimmingCharacters(in: .whitespacesAndNewlines)
        if edited.isEmpty { return "ข้อความว่างใช้เป็นตัวอย่างไม่ได้" }
        if edited == result.trimmingCharacters(in: .whitespacesAndNewlines) { return "ยังไม่ได้แก้อะไร" }
        let limit = [RewriteExample].maxLength
        return max(edited.count, spoken.count) > limit ? "ยาวเกิน \(limit) ตัวอักษร ใช้เป็นตัวอย่างไม่ได้" : nil
    }

    var body: some View {
        let problem = Self.problem(spoken: entry.transcript, result: entry.text, edited: edited)
        VStack(alignment: .leading, spacing: 12) {
            Text("แก้ให้เป็นแบบที่อยากได้")
            VStack(alignment: .leading, spacing: 4) {
                Text("ที่พูด").font(.caption).foregroundStyle(.secondary)
                ViewThatFits(in: .vertical) {
                    spoken
                    ScrollView { spoken }
                }
                .frame(maxHeight: 90)
            }
            TextEditor(text: $edited).font(.body).frame(height: 130).border(.separator)
            Text(problem ?? "ซาบูจะใช้เป็นตัวอย่างของโหมด\(mode.name)ครั้งต่อไป").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("คัดลอก") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(edited, forType: .string)
                }
                Spacer()
                Button("ยกเลิก", action: close).keyboardShortcut(.cancelAction)
                Button("จำเป็นตัวอย่าง") {
                    model.remember(RewriteExample(
                        mode: mode, ending: entry.ending ?? model.settings.politeEnding, spoken: entry.transcript,
                        written: edited.trimmingCharacters(in: .whitespacesAndNewlines)))
                    close()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(problem != nil)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private var spoken: some View {
        Text(entry.transcript).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }
}
