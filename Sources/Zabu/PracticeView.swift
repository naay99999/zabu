import SwiftUI
import ZabuCore
import ZabuSystem

enum Readiness { case loading, failed, ready }

/// What to do now: wait, hold the key, or try again after nothing was heard.
struct SpeakPrompt: View {
    let model: AppModel
    let readiness: Readiness
    let problem: String?

    var body: some View {
        let key = model.settings.hotkey.inSentence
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
                Button(L("ลองอีกครั้ง", "Try again")) { Task { await model.loadSpeech() } }
            }
        case .ready:
            VStack(alignment: .leading, spacing: 12) {
                Text(L("กด\(key) ค้างไว้ อ่านประโยคนี้ แล้วปล่อย", "Hold \(key), read this sentence, then let go")).font(.headline)
                if let problem { NothingHeard(problem: problem) }
            }
        }
    }
}

/// Stays on the page, because the notice in the bar is gone after a few seconds.
struct NothingHeard: View {
    let problem: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(problem, systemImage: "exclamationmark.triangle").font(.headline)
            Text(L("กดปุ่มค้างไว้จนพูดจบ แล้วค่อยปล่อย ถ้ายังไม่ได้ ตรวจว่า Mac เลือกไมค์ถูกตัว", "Keep holding the key until you finish talking. If that does not help, check that your Mac uses the right microphone."))
            Button(L("ตรวจไมค์…", "Check the microphone…")) {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension?input")!)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ZabuTint().clipShape(.rect(cornerRadius: 10)))
    }
}

/// One everyday sentence, so the first try is about the key and nothing else.
struct HelloPage: View {
    static var example: String { "พรุ่งนี้บ่ายสองเจอกันนะ" }
    let model: AppModel
    let session: PracticeSession
    let readiness: Readiness

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(Self.example).font(.title2).fixedSize(horizontal: false, vertical: true)
            Divider()
            if let heard = session.heard {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("ซาบูได้ยิน", "Zabu heard")).font(.caption).foregroundStyle(.secondary)
                    Text(heard.transcript).font(.title3).fixedSize(horizontal: false, vertical: true)
                }
                Label(L("ใช้เป็นแล้ว ถ้ายังไม่ตรง กดปุ่มแล้วพูดใหม่ได้เลย", "That is how it works. If it is not quite right, hold the key and say it again."), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green).fixedSize(horizontal: false, vertical: true)
            } else {
                SpeakPrompt(model: model, readiness: readiness, problem: session.problem)
            }
            Spacer(minLength: 0)
            HStack {
                if session.heard == nil { Button(L("ข้าม", "Skip")) { session.next() } }
                Spacer()
                if session.heard != nil { Button(L("ต่อไป", "Next")) { session.next() }.keyboardShortcut(.defaultAction) }
            }
        }
    }
}

/// A pretend chat, for the one thing the other pages leave out: the text goes where the cursor is.
struct TryOutPage: View {
    let model: AppModel
    @Bindable var session: PracticeSession
    let readiness: Readiness
    @FocusState private var isInField: Bool

    var body: some View {
        let key = model.settings.hotkey.inSentence
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("เย็นนี้กินอะไรดี", "What shall we eat tonight?"))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.quaternary, in: .rect(cornerRadius: 12))
                TextField(L("ช่องพิมพ์ข้อความ", "Message"), text: $session.draft, prompt: Text(L("คลิกตรงนี้", "Click here")), axis: .vertical)
                    .textFieldStyle(.roundedBorder).lineLimit(1...4).focused($isInField)
            }
            .padding(14)
            .background(ZabuTint().clipShape(.rect(cornerRadius: 10)))
            if readiness == .ready {
                VStack(alignment: .leading, spacing: 8) {
                    step(1, L("คลิกในช่องพิมพ์ข้อความ", "Click in the message box"), isDone: isInField || !session.draft.isEmpty)
                    step(2, L("กด\(key) ค้างไว้ แล้วพูดคำตอบ", "Hold \(key) and say your answer"), isDone: !session.draft.isEmpty)
                    step(3, L("ปล่อยปุ่ม ข้อความจะขึ้นในช่อง", "Let go, and the text appears in the box"), isDone: !session.draft.isEmpty)
                }
            } else {
                SpeakPrompt(model: model, readiness: readiness, problem: nil)
            }
            if session.missedField {
                Label(L("ซาบูได้ยินแล้ว แต่ยังไม่รู้ว่าจะพิมพ์ตรงไหน คลิกในช่องก่อน แล้วพูดใหม่", "Zabu heard you but does not know where to type. Click in the box first, then say it again."), systemImage: "cursorarrow.click")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let problem = session.problem { NothingHeard(problem: problem) }
            if !session.draft.isEmpty {
                Text(L("ในแอปอื่นก็ทำแบบนี้ ซาบูไม่กดส่งให้ คุณจึงได้อ่านก่อนเสมอ", "It works the same in other apps. Zabu never sends anything, so you can always read it first."))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack {
                if session.draft.isEmpty { Button(L("ข้าม", "Skip")) { session.next() } }
                Spacer()
                if !session.draft.isEmpty { Button(L("ต่อไป", "Next")) { session.next() }.keyboardShortcut(.defaultAction) }
            }
        }
        .onChange(of: isInField) { session.isInField = isInField }
        .onDisappear { session.isInField = false }
    }

    private func step(_ number: Int, _ text: String, isDone: Bool) -> some View {
        Label(text, systemImage: isDone ? "checkmark.circle.fill" : "\(number).circle")
            .foregroundStyle(isDone ? .green : .primary)
            .accessibilityValue(isDone ? L("เสร็จแล้ว", "Done") : "")
    }
}

/// Sentences to read aloud, and the words Zabu heard differently.
struct PracticePage: View {
    let model: AppModel
    @Bindable var session: PracticeSession
    let readiness: Readiness

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("ประโยคที่ \(session.index + 1) จาก \(PracticeSentence.all.count)", "Sentence \(session.index + 1) of \(PracticeSentence.all.count)"))
                .foregroundStyle(.secondary).monospacedDigit()
            Text(session.sentence.text).font(.title2).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Divider()
            if let heard = session.heard, let result = session.result {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("ซาบูได้ยิน", "Zabu heard")).font(.caption).foregroundStyle(.secondary)
                    Text(marked(heard.transcript, result)).fixedSize(horizontal: false, vertical: true)
                }
                explanation(result)
            } else {
                SpeakPrompt(model: model, readiness: readiness, problem: session.problem)
            }
            Spacer(minLength: 0)
            buttons
        }
    }

    @ViewBuilder private func explanation(_ result: PracticeResult) -> some View {
        switch result {
        case .correct: Label(L("ตรงเป๊ะ", "Exactly right"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .otherWords:
            Label(L("คำอังกฤษถูกหมด มีคำอื่นต่างไปนิดหน่อย", "The English words are right. A few other words differ."), systemImage: "checkmark.circle").foregroundStyle(.secondary)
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
        L("\"\(correction.heard)\" คือ \(correction.wanted)", "\"\(correction.heard)\" means \(correction.wanted)")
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
            Button(L("ข้ามการฝึก", "Skip practice")) { session.skipPage() }
            Spacer()
            if session.result != nil {
                let isUnclear = session.result == .tryAgain
                Button(L("พูดใหม่", "Say it again")) { session.retry() }.keyboardShortcut(isUnclear ? .defaultAction : nil)
                Button(remembersSomething ? L("จำแล้วไปต่อ", "Remember and continue") : L("ต่อไป", "Next")) { session.learnAndContinue() }
                    .keyboardShortcut(isUnclear ? nil : .defaultAction)
            }
        }
    }
}

/// Whether words that came from English are written in Thai or in English.
struct StylePicker: View {
    let model: AppModel

    var body: some View {
        Picker(selection: Binding(get: { model.settings.useDevVocabulary }, set: { on in model.update { $0.useDevVocabulary = on } })) {
            option(L("ธรรมดา", "Plain"), L("จองคลาสโยคะวันเสาร์", "In Thai letters: จองคลาสโยคะวันเสาร์")).tag(false)
            option(L("อังกฤษปนไทย", "English mixed in"), L("จอง class โยคะวันเสาร์", "In English letters: จอง class โยคะวันเสาร์")).tag(true)
        } label: {
            Text(L("คำอังกฤษ", "English words"))
        }
        .pickerStyle(.radioGroup)
    }

    private func option(_ name: String, _ example: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            Text(example).foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
    }
}

struct StylePage: View {
    let model: AppModel
    let session: PracticeSession

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("เมื่อพูดว่า \"จองคลาสโยคะวันเสาร์\" อยากได้แบบไหน", "When you say “จองคลาสโยคะวันเสาร์”, what would you like to get?")).font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            StylePicker(model: model).labelsHidden()
            HStack {
                Spacer()
                Button(L("ต่อไป", "Next")) { session.next() }.keyboardShortcut(.defaultAction)
            }
        }
    }
}

struct ComfortPage: View {
    let model: AppModel
    let session: PracticeSession

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Form {
                PositionRow(model: model)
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
            if model.downloads(for: mode).status != .ready {
                ModelDownloadView(downloads: model.downloads(for: mode))
            } else if !model.aiHotkeyIsActive {
                AIKeyPicker(model: model)
            } else {
                AITrial(heard: session.heard, key: Shortcut.shortName(of: model.settings.aiHotkey), mode: mode)
                if let problem = session.problem { NothingHeard(problem: problem) }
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
    let model: AppModel
    let session: PracticeSession
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if session.kind != .again { howTo }
            if session.learned.isEmpty {
                if session.kind == .again { Text(session.heardEverything ? L("ซาบูฟังคุณถูกอยู่แล้ว", "Zabu already hears you well") : L("ไว้ฝึกต่อเมื่อไรก็ได้", "Practise more whenever you like")).font(.headline) }
            } else {
                Text(L("คำที่ซาบูจำได้แล้ว", "What Zabu learned")).font(.headline)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(session.learned, id: \.heard) { Text("\($0.heard) → \(Text($0.wanted).bold())") }
                }
            }
            Text(L("ถ้าซาบูฟังผิด แก้คำได้ในประวัติ แล้วซาบูจะจำ", "If Zabu mishears a word, correct it in the history and Zabu remembers it."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(session.kind == .firstRun ? L("เริ่มใช้งาน", "Get started") : L("เสร็จแล้ว", "Done"), action: close).keyboardShortcut(.defaultAction)
            }
        }
    }

    private var howTo: some View {
        let key = model.settings.hotkey.inSentence
        return VStack(alignment: .leading, spacing: 10) {
            Label(L("คลิกตรงที่อยากพิมพ์", "Click where you want to type"), systemImage: "1.circle")
            Label(L("กด\(key) ค้างไว้ แล้วพูด", "Hold \(key) and talk"), systemImage: "2.circle")
            Label(L("ปล่อยปุ่ม แล้วข้อความจะขึ้นมา", "Let go, and the text appears"), systemImage: "3.circle")
            Text(L("จะพูดยาว ให้แตะปุ่มหนึ่งครั้งแทนการกดค้าง แล้วแตะอีกครั้งเมื่อพูดจบ กด Esc เพื่อยกเลิก", "To talk for longer, tap the key instead of holding it, and tap again when you are done. Esc cancels."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Image(nsImage: MenuBarIcon.image(for: .ready)).accessibilityHidden(true)
                Text(L("ซาบูอยู่ที่แถบเมนูด้านบนของจอ กดไอคอนนี้เพื่อดูประวัติหรือตั้งค่า", "Zabu lives in the menu bar at the top of the screen. Click this icon for the history and settings."))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ZabuTint().clipShape(.rect(cornerRadius: 10)))
            // Without this the key is back to normal after a restart, which looks as if Zabu broke.
            VStack(alignment: .leading, spacing: 6) {
                LoginRows(model: model)
                Text(L("ถ้าปิดไว้ หลังเปิดเครื่องใหม่ต้องเปิด Zabu เองก่อน ปุ่มจึงจะใช้ได้", "If this is off, open Zabu yourself after a restart before you use the key."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.switch)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ZabuTint().clipShape(.rect(cornerRadius: 10)))
        }
    }
}
