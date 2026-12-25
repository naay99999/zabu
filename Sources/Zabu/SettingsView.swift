import SwiftUI
import ZabuCore
import ZabuSystem

struct SettingsView: View {
    @Bindable var model: AppModel
    var openHistory: () -> Void = {}
    var openPractice: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            if model.settingsNotSaved { SettingsProblem().padding(.top, 10) }
            tabs
        }
        .frame(width: 580, height: 520)
        // The user can change it in System Settings while this window is open.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshLoginItem()
        }
        .onAppear { model.refreshLoginItem() }
    }

    private var tabs: some View {
        TabView(selection: $model.settingsTab) {
            GeneralSettings(model: model).tabItem { Label(L("ทั่วไป", "General"), systemImage: "gearshape") }.tag(AppModel.SettingsTab.general)
            AISettings(model: model).tabItem { Label(L("ปุ่ม AI", "AI Key"), systemImage: "sparkles") }.tag(AppModel.SettingsTab.ai)
            VocabularySettings(model: model, openPractice: openPractice).tabItem { Label(L("ศัพท์", "Words"), systemImage: "character.book.closed") }
                .tag(AppModel.SettingsTab.words)
            ModelsSettings(model: model).tabItem { Label(L("ดาวน์โหลด", "Downloads"), systemImage: "internaldrive") }
                .tag(AppModel.SettingsTab.models)
            HistorySettings(model: model, openHistory: openHistory)
                .tabItem { Label(L("ประวัติ", "History"), systemImage: "clock.arrow.circlepath") }.tag(AppModel.SettingsTab.history)
        }
    }
}

struct SettingsProblem: View {
    static var text: String { L("บันทึกไม่สำเร็จ การเปลี่ยนล่าสุดจะหายเมื่อปิดแอป ตรวจพื้นที่ว่างในเครื่อง", "Could not save. The latest change will be lost when Zabu quits. Check the free space on this Mac.") }

    var body: some View {
        Label(Self.text, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.red)
    }
}

struct GeneralSettings: View {
    let model: AppModel

    var body: some View {
        Form {
            Section(L("ปุ่มสำหรับพูด", "Key for talking")) { HotkeyPicker(model: model) }
            Section(L("ซาบู", "Zabu")) {
                Toggle(isOn: Binding(
                    get: { model.settings.showsCharacter }, set: { on in model.update { $0.showsCharacter = on } })
                ) {
                    Text(L("แสดงซาบูตอนฟัง", "Show Zabu while listening"))
                    Text(L("การแจ้งปัญหายังขึ้นเสมอ แม้ปิดซาบูไว้", "Problems are always shown, even with Zabu hidden"))
                }
                PositionRow(model: model)
                Toggle(isOn: Binding(
                    get: { model.settings.showsLiveText }, set: { on in model.update { $0.showsLiveText = on } })
                ) {
                    Text(L("ข้อความสดระหว่างพูด", "Live text while talking"))
                    Text(L("เป็นฉบับร่าง ข้อความที่วางจริงแม่นกว่า", "A draft. The pasted text is more accurate."))
                }
                .disabled(!model.settings.showsCharacter)
                Toggle(L("ขยับตามเสียง", "Move with your voice"), isOn: Binding(
                    get: { model.settings.movesWithVoice }, set: { on in model.update { $0.movesWithVoice = on } }))
                .disabled(!model.settings.showsCharacter)
            }
            LanguagePicker(canReopen: !model.controller.isActive)
            Section(L("การเปิดแอป", "Startup")) {
                LoginRows(model: model)
            }
            Section(L("ข้อความ", "Text")) {
                StylePicker(model: model)
                Toggle(L("ตัดคำติดปาก (เอ่อ อืม เอิ่ม)", "Remove filler words (เอ่อ อืม เอิ่ม)"), isOn: Binding(
                    get: { model.settings.removeFillers }, set: { on in model.update { $0.removeFillers = on } }))
            }
        }
        .formStyle(.grouped)
    }
}

/// Where the bar appears.
struct PositionRow: View {
    let model: AppModel

    var body: some View {
        LabeledContent {
            VStack(alignment: .trailing, spacing: 8) {
                PositionGrid(position: model.settings.barPosition) { position in
                    model.choose(position)
                }
                Button(L("ลากวางเอง…", "Place by hand…")) { model.pickBarPosition() }
            }
        } label: {
            Text(L("ตำแหน่งบนจอ", "Position on screen"))
            Text(model.settings.barPosition.name)
        }
    }
}

struct LoginRows: View {
    let model: AppModel

    var body: some View {
        Group {
            Toggle(L("เปิด Zabu เมื่อเข้าเครื่อง", "Open Zabu at login"), isOn: Binding(
                get: { model.loginItemStatus != .off }, set: { model.setOpensAtLogin($0) }))
            if model.loginItemStatus == .needsApproval {
                LabeledContent(L("macOS ปิดไว้ ต้องอนุญาตใน Login Items", "Turned off by macOS. Allow it in Login Items.")) {
                    Button(L("เปิด System Settings…", "Open System Settings…")) { SystemLoginItem.openSystemSettings() }
                }
            }
            if model.loginItemFailed {
                Label(L("เปลี่ยนไม่สำเร็จ ลองย้าย Zabu ไปไว้ใน Applications", "Could not change it. Try moving Zabu to Applications."), systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }
}

struct VocabularySettings: View {
    let model: AppModel
    var openPractice: () -> Void = {}
    @State private var term = ""
    @State private var aliases = ""

    private var newAliases: [String] {
        aliases.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var body: some View {
        let count = model.settings.learnedWordCount
        Form {
            Section {
                ZabuBanner(.greeting) {
                    Text(count == 0 ? L("ซาบูยังไม่รู้จักคำของคุณ", "Zabu does not know your words yet") : L("ซาบูจำคำของคุณได้ \(count) คำแล้ว", "Words Zabu learned from you: \(count)")).font(.headline)
                    Text(L("แก้คำที่ผิดในหน้าต่างประวัติ หรือเพิ่มเองด้านล่าง", "Correct words in the history window, or add them below")).foregroundStyle(.secondary)
                    if model.settings.useDevVocabulary {
                        Button(L("ฝึกกับซาบู…", "Practise with Zabu…"), action: openPractice).disabled(model.speech.status != .ready)
                    }
                }
                .padding(.vertical, 6)
            }
            Section {
                Toggle(isOn: Binding(
                    get: { model.settings.boostsWords }, set: { on in model.update { $0.boostsWords = on } })
                ) {
                    Text(L("ตั้งใจฟังศัพท์ในรายการนี้", "Listen for the words in this list"))
                    Text(L("ได้ยินคำในแท็บนี้แม่นขึ้น ใช้เวลาเพิ่มไม่ถึง 0.1 วินาที", "Hears the words on this tab better. Adds less than 0.1 seconds."))
                }
                if model.settings.boostsWords, model.settings.wordsLeftOut(dev: model.devVocabulary) > 0 {
                    Text(L("ตั้งใจฟังได้ \(WordList.limit) คำ เริ่มจากคำที่คุณสอนล่าสุด คำที่เหลือยังถูกแก้ให้ตามปกติ", "Zabu listens for up to \(WordList.limit) words, newest first. The others are still corrected as usual."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section(L("ศัพท์ของฉัน", "My words")) {
                ForEach(model.settings.vocabulary) { entry in
                    LabeledContent(entry.term) {
                        HStack {
                            Text(entry.aliases.joined(separator: ", ")).foregroundStyle(.secondary)
                            Button(L("ลบ \(entry.term)", "Delete \(entry.term)"), systemImage: "trash") {
                                model.update { $0.vocabulary.removeAll { $0.term == entry.term } }
                            }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }
                }
                HStack {
                    TextField(L("อยากได้", "Wanted"), text: $term, prompt: Text(L("ณัฐธิดา", "Natthida")))
                    TextField(L("ที่มักได้", "Often heard as"), text: $aliases, prompt: Text(L("นัดธิดา, นัดทิดา", "นัดธิดา, นัดทิดา")))
                    Button(L("เพิ่ม", "Add"), action: add)
                        .disabled(term.trimmingCharacters(in: .whitespaces).isEmpty || newAliases.isEmpty)
                }
                .labelsHidden()
            }
            if model.settings.useDevVocabulary {
                Section {
                    DisclosureGroup(L("คำที่เขียนเป็นอังกฤษให้ (\(model.devVocabulary.count))", "Words written in English (\(model.devVocabulary.count))")) {
                        ForEach(model.devVocabulary) { entry in
                            Toggle(isOn: Binding(
                                get: { !model.settings.disabledBuiltIn.contains(entry.term) },
                                set: { on in
                                    model.update {
                                        if on { $0.disabledBuiltIn.remove(entry.term) } else { $0.disabledBuiltIn.insert(entry.term) }
                                    }
                                })
                            ) {
                                Text(entry.term)
                                Text(entry.aliases.joined(separator: ", "))
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        let wanted = term.trimmingCharacters(in: .whitespaces)
        model.update { settings in
            for alias in newAliases { settings.learn(Correction(heard: alias, wanted: wanted)) }
        }
        term = ""
        aliases = ""
    }
}

struct AboutView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ZabuHead(.ready).frame(height: 64)
                VStack(alignment: .leading) {
                    Text("Zabu").font(.title.bold())
                    Text(L("ยิ่งใช้ ยิ่งรู้ใจ", "Knows you better every day")).foregroundStyle(.secondary)
                }
            }
            Text(L("แปลงเสียงพูดเป็นข้อความบนเครื่องของคุณ โค้ดใช้สัญญาอนุญาต MIT", "Turns speech into text on your Mac. The code is under the MIT license."))
            if let licences = Bundle.main.url(forResource: "THIRD-PARTY", withExtension: "txt") {
                Button(L("สัญญาอนุญาตของซอฟต์แวร์ที่ใช้", "Licences of the software inside")) { NSWorkspace.shared.open(licences) }
            }
            Divider()
            Text(L("โมเดลเสียง", "Speech models")).font(.headline)
            Text(L("VISAI OpenSpeech โดย VISAI AI แปลงเป็น Core ML โดย tawankri ใช้สัญญาอนุญาต CC BY-SA 4.0 Zabu ใช้ไฟล์โมเดลโดยไม่ได้แก้ไข และรวมค่าสถิติเสียง (mel mean/std) จากโมเดลไว้ในแอป", "VISAI OpenSpeech by VISAI AI, converted to Core ML by tawankri, under CC BY-SA 4.0. Zabu uses the model files unchanged and includes sound statistics (mel mean/std) from the model."))
            Link(L("โมเดลต้นฉบับ", "Original model"), destination: URL(string: "https://huggingface.co/VISAI-AI/visai-openspeech-offline-flash-preview")!)
            Link(L("ไฟล์ Core ML", "Core ML files"), destination: URL(string: "https://huggingface.co/tawankri/visai-openspeech-flash-coreml")!)
            Link("CC BY-SA 4.0", destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
            Text(L("Typhoon ASR Edge โดย SCB 10X ใช้ตั้งใจฟังศัพท์ในรายการ Zabu แปลงเป็น Core ML แบบ 8 บิตและรวมไว้ในแอป ไฟล์ที่แปลงแล้วใช้ CC BY-SA 4.0 เช่นกัน วิธีค้นหาคำดัดแปลงจากโค้ดของ Warit Sirichotedumrong (Apache 2.0)", "Typhoon ASR Edge by SCB 10X listens for the words in the list. Zabu converted it to 8-bit Core ML and includes it. The converted files are also under CC BY-SA 4.0. The word search is adapted from code by Warit Sirichotedumrong (Apache 2.0)."))
            Link("Typhoon ASR Edge", destination: URL(string: "https://huggingface.co/typhoon-ai/typhoon-asr-edge")!)
            Link(L("โค้ดค้นหาคำ", "Word search code"), destination: URL(string: "https://github.com/warit-s/typhoon-asr-edge")!)
            Text(L("โมเดลเรียบเรียง", "Rewriting model")).font(.headline)
            Text(L("Typhoon 2.5 โดย SCB 10X แปลงเป็น MLX โดย tawankri ใช้สัญญาอนุญาต Apache 2.0 ทำงานด้วย MLX และ mlx-swift-lm (MIT) กับ swift-transformers (Apache 2.0)", "Typhoon 2.5 by SCB 10X, converted to MLX by tawankri, under Apache 2.0. Runs on MLX and mlx-swift-lm (MIT) with swift-transformers (Apache 2.0)."))
            Link(L("ไฟล์ MLX", "MLX files"), destination: URL(string: "https://huggingface.co/tawankri/typhoon2.5-qwen3-4b-mlx-4Bit")!)
            Text(L("โมเดลแปล", "Translation model")).font(.headline)
            Text(L("ChindaMT 4B โดย iApp AI Research แปลงเป็น MLX โดย veha ใช้สัญญาอนุญาต Apache 2.0", "ChindaMT 4B by iApp AI Research, converted to MLX by veha, under Apache 2.0."))
            Link(L("ไฟล์ MLX ของ ChindaMT", "MLX files of ChindaMT"), destination: URL(string: "https://huggingface.co/veha/ChindaMT-4B-MLX-4bit")!)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
