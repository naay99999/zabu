import SwiftUI
import ZabuCore
import ZabuSystem

/// Sentences to read aloud, and the words Zabu heard differently.
struct PracticePage: View {
    enum Readiness { case loading, failed, ready }

    let model: AppModel
    @Bindable var session: PracticeSession
    let readiness: Readiness

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L("ลองอ่านประโยคนี้", "Read this sentence aloud")).font(.headline)
                Spacer()
                Text("\(session.index + 1)/\(PracticeSentence.all.count)").foregroundStyle(.secondary).monospacedDigit()
                    .accessibilityLabel(L("ประโยคที่ \(session.index + 1) จาก \(PracticeSentence.all.count)", "Sentence \(session.index + 1) of \(PracticeSentence.all.count)"))
            }
            Text(session.sentence.text).font(.title2).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Divider()
            if let heard = session.heard, let result = session.result {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("ซาบูได้ยิน", "Zabu heard")).font(.caption).foregroundStyle(.secondary)
                    Text(marked(heard.transcript, result)).fixedSize(horizontal: false, vertical: true)
                }
                explanation(result)
            } else {
                waiting
            }
            Spacer(minLength: 0)
            buttons
        }
    }

    @ViewBuilder private var waiting: some View {
        let key = Shortcut.shortName(of: model.settings.hotkey)
        switch readiness {
        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(DictationController.Status.loadingModel.label)
            }
            .foregroundStyle(.secondary)
        case .failed:
            HStack {
                Label(DictationController.Status.loadFailed.label, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                Button(L("ลองโหลดโมเดลอีกครั้ง", "Try loading the model again")) { Task { await model.loadSpeech() } }
            }
        case .ready:
            Text(L("กด \(key) ค้าง แล้วอ่านประโยคนี้", "Hold \(key) and read this sentence")).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func explanation(_ result: PracticeResult) -> some View {
        switch result {
        case .correct: Label(L("ตรงเป๊ะ", "Exactly right"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .otherWords:
            Label(L("ศัพท์ถูกหมด มีคำอื่นต่างไปนิดหน่อย", "The terms are right. A few other words differ."), systemImage: "checkmark.circle").foregroundStyle(.secondary)
        case .tryAgain:
            Label(L("ยังเทียบไม่ได้ ลองอ่านอีกครั้ง", "Zabu could not compare this. Please read it again."), systemImage: "arrow.counterclockwise").foregroundStyle(.secondary)
        case .misheard(let corrections):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(corrections, id: \.heard) { correction in
                    Toggle(meaning(correction), isOn: Binding(
                        get: { !session.rejected.contains(correction.heard) },
                        set: { on in if on { session.rejected.remove(correction.heard) } else { session.rejected.insert(correction.heard) } }))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(ZabuTint().clipShape(.rect(cornerRadius: 10)))
        }
    }

    private func meaning(_ correction: Correction) -> String {
        CodeContext.scope(heard: correction.heard, term: correction.wanted) == .aboutCode
            ? L("เวลาพูดเรื่องโค้ด \"\(correction.heard)\" คือ \(correction.wanted)", "When talking about code, \"\(correction.heard)\" means \(correction.wanted)")
            : L("\"\(correction.heard)\" คือ \(correction.wanted)", "\"\(correction.heard)\" means \(correction.wanted)")
    }

    private func marked(_ text: String, _ result: PracticeResult) -> AttributedString {
        var marked = AttributedString(text)
        guard case .misheard(let corrections) = result else { return marked }
        for correction in corrections {
            guard let range = marked.range(of: correction.heard) else { continue }
            marked[range].inlinePresentationIntent = .stronglyEmphasized
            marked[range].underlineStyle = .single
        }
        return marked
    }

    private var remembersSomething: Bool {
        guard case .misheard(let corrections) = session.result else { return false }
        return corrections.contains { !session.rejected.contains($0.heard) }
    }

    private var buttons: some View {
        HStack {
            Button(L("ข้าม", "Skip")) { session.skipPage() }
            Spacer()
            if session.result != nil {
                Button(L("พูดใหม่", "Say it again")) { session.retry() }
                Button(remembersSomething ? L("จำแล้วไปต่อ", "Remember and continue") : L("ต่อไป", "Next")) { session.learnAndContinue() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

struct ComfortPage: View {
    let model: AppModel
    let session: PracticeSession

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("ปรับให้ถูกใจ", "Make it yours")).font(.headline)
            Form {
                PositionRow(model: model)
                LoginRows(model: model)
            }
            .formStyle(.grouped).scrollDisabled(true).fixedSize(horizontal: false, vertical: true)
            // The form brings margins of its own.
            .padding(.horizontal, -20).padding(.vertical, -16)
            HStack {
                Spacer()
                Button(L("ต่อไป", "Next")) { session.next() }.keyboardShortcut(.defaultAction)
            }
        }
    }
}

struct AIPage: View {
    static let example = "ส่งงานวันจันทร์ เอ้ย วันอังคาร"
    let model: AppModel
    let session: PracticeSession

    var body: some View {
        let mode = model.settings.rewriteMode
        VStack(alignment: .leading, spacing: 16) {
            Text(L("ลองปุ่ม AI (ทดลอง)", "Try the AI key (experimental)")).font(.headline)
            Text(L("ปุ่มนี้เรียบเรียงสิ่งที่พูดก่อนวาง เช่น ตัดส่วนที่พูดแก้กลางประโยค", "This key tidies up what you say before pasting it. For example, it drops what you take back."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.downloads(for: mode).status != .ready {
                ModelDownloadView(downloads: model.downloads(for: mode))
            } else if !model.aiHotkeyIsActive {
                AIKeyPicker(model: model)
            } else {
                AITrial(heard: session.heard, key: Shortcut.shortName(of: model.settings.aiHotkey), mode: mode)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(session.heard?.rewrite == nil ? L("ข้าม", "Skip") : L("ต่อไป", "Next")) { session.next() }.keyboardShortcut(.defaultAction)
            }
        }
    }
}

struct AITrial: View {
    let heard: HistoryEntry?
    let key: String
    let mode: RewriteMode

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AIPage.example).font(.title2)
            Text(L("กด \(key) ค้าง แล้วอ่านประโยคนี้ โหมดตอนนี้: \(mode.name)", "Hold \(key) and read this sentence. Current mode: \(mode.name)")).foregroundStyle(.secondary)
            if let heard {
                Divider()
                part(L("ที่พูด", "What you said"), heard.transcript)
                if let rewrite = heard.rewrite {
                    part(L("ที่ได้", "What you get"), rewrite)
                } else {
                    Text(L("ครั้งนี้ไม่ได้ผ่าน AI ลองกด \(key)", "This one was not rewritten. Try \(key).")).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SummaryPage: View {
    let session: PracticeSession
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if session.learned.isEmpty {
                Text(session.heardEverything ? L("ซาบูฟังคุณถูกอยู่แล้ว", "Zabu already hears you well") : L("ยังไม่ได้สอนคำ", "No words taught yet")).font(.headline)
            } else {
                Text(L("คำที่ซาบูจำได้แล้ว", "What Zabu learned")).font(.headline)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(session.learned, id: \.heard) { Text("\($0.heard) → \(Text($0.wanted).bold())") }
                }
            }
            Text(L("แก้คำต่อได้ในประวัติ และฝึกอีกครั้งได้ในหน้าตั้งค่า แท็บศัพท์", "You can correct more words in the history, and practise again in Settings, Words."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(session.kind == .firstRun ? L("เริ่มใช้งาน", "Get started") : L("เสร็จแล้ว", "Done"), action: close).keyboardShortcut(.defaultAction)
            }
        }
    }
}
