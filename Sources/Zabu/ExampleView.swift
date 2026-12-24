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
        if edited.isEmpty { return L("ข้อความว่างใช้เป็นตัวอย่างไม่ได้", "An empty text cannot be an example") }
        if edited == result.trimmingCharacters(in: .whitespacesAndNewlines) { return L("ยังไม่ได้แก้อะไร", "Nothing changed yet") }
        let limit = [RewriteExample].maxLength
        return max(edited.count, spoken.count) > limit ? L("ยาวเกิน \(limit) ตัวอักษร ใช้เป็นตัวอย่างไม่ได้", "Longer than \(limit) characters, too long for an example") : nil
    }

    var body: some View {
        let problem = Self.problem(spoken: entry.transcript, result: entry.text, edited: edited)
        VStack(alignment: .leading, spacing: 12) {
            Text(L("แก้ให้เป็นแบบที่อยากได้", "Change it to what you wanted"))
            VStack(alignment: .leading, spacing: 4) {
                Text(L("ที่พูด", "What you said")).font(.caption).foregroundStyle(.secondary)
                // Longer texts cannot be examples, so what is cut off is not needed.
                Text(entry.transcript).textSelection(.enabled).lineLimit(8).fixedSize(horizontal: false, vertical: true)
            }
            TextEditor(text: $edited).font(.body).frame(height: 130).border(.separator)
            Text(problem ?? L("ซาบูจะใช้เป็นตัวอย่างของโหมด\(mode.name)ครั้งต่อไป", "Zabu will use it as an example for \(mode.name) from now on")).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(L("คัดลอก", "Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(edited, forType: .string)
                }
                Spacer()
                Button(L("ยกเลิก", "Cancel"), action: close).keyboardShortcut(.cancelAction)
                Button(L("จำเป็นตัวอย่าง", "Remember as example")) {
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
}
