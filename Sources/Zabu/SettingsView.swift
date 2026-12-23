import SwiftUI
import ZabuCore
import ZabuSystem

struct SettingsView: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if model.settingsNotSaved { SettingsProblem().padding(.top, 10) }
            tabs
        }
        .frame(width: 560, height: 480)
        // The user can change it in System Settings while this window is open.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshLoginItem()
        }
        .onAppear { model.refreshLoginItem() }
    }

    private var tabs: some View {
        TabView {
            GeneralSettings(model: model).tabItem { Label("ทั่วไป", systemImage: "gearshape") }
            VocabularySettings(model: model).tabItem { Label("ศัพท์", systemImage: "character.book.closed") }
            AboutView().tabItem { Label("เกี่ยวกับ", systemImage: "info.circle") }
        }
    }
}

struct SettingsProblem: View {
    static let text = "บันทึกไม่สำเร็จ การเปลี่ยนล่าสุดจะหายเมื่อปิดแอป ตรวจพื้นที่ว่างในเครื่อง"

    var body: some View {
        Label(Self.text, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.red)
    }
}

private struct GeneralSettings: View {
    let model: AppModel

    var body: some View {
        Form {
            Section("ปุ่มลัด") { HotkeyPicker(model: model) }
            Section("ซาบู") {
                Toggle(isOn: Binding(
                    get: { model.settings.showsCharacter }, set: { on in model.update { $0.showsCharacter = on } })
                ) {
                    Text("แสดงซาบูตอนฟัง")
                    Text("การแจ้งปัญหายังขึ้นเสมอ แม้ปิดซาบูไว้")
                }
                LabeledContent {
                    VStack(alignment: .trailing, spacing: 8) {
                        PositionGrid(position: model.settings.barPosition) { position in
                            model.update { $0.barPosition = position }
                        }
                        Button("ลากวางเอง…") { model.pickBarPosition() }
                    }
                } label: {
                    Text("ตำแหน่งบนจอ")
                    Text(model.settings.barPosition.name)
                }
                Toggle(isOn: Binding(
                    get: { model.settings.showsLiveText }, set: { on in model.update { $0.showsLiveText = on } })
                ) {
                    Text("ข้อความสดระหว่างพูด")
                    Text("เป็นฉบับร่าง ข้อความที่วางจริงแม่นกว่า")
                }
                .disabled(!model.settings.showsCharacter)
                Toggle("ขยับตามเสียง", isOn: Binding(
                    get: { model.settings.movesWithVoice }, set: { on in model.update { $0.movesWithVoice = on } }))
                .disabled(!model.settings.showsCharacter)
            }
            Section("โมเดล") {
                Picker("โหมด", selection: Binding(get: { model.settings.mode }, set: { mode in model.update { $0.mode = mode } })) {
                    Text("ละเอียด (แนะนำ)").tag(EngineMode.accurate)
                    Text("เร็ว").tag(EngineMode.fast)
                }
                Text("โหมดละเอียดเขียนคำอังกฤษได้ถูกต้องกว่า โหมดเร็วตอบไวกว่าเล็กน้อย").font(.caption).foregroundStyle(.secondary)
                HStack {
                    ModelDownloadView(model: model)
                    Spacer()
                    if model.modelStatus == .ready {
                        Button("ลบโมเดล", role: .destructive) { Task { await model.deleteModel() } }
                    }
                }
            }
            Section("การเปิดแอป") {
                Toggle("เปิด Zabu เมื่อเข้าเครื่อง", isOn: Binding(
                    get: { model.loginItemStatus != .off }, set: { model.setOpensAtLogin($0) }))
                if model.loginItemStatus == .needsApproval {
                    LabeledContent("macOS ปิดไว้ ต้องอนุญาตใน Login Items") {
                        Button("เปิด System Settings…") { SystemLoginItem.openSystemSettings() }
                    }
                }
                if model.loginItemFailed {
                    Label("เปลี่ยนไม่สำเร็จ ลองย้าย Zabu ไปไว้ใน Applications", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.red)
                }
            }
            Section("ข้อความ") {
                Toggle("ตัดคำติดปาก (เอ่อ อืม เอิ่ม)", isOn: Binding(
                    get: { model.settings.removeFillers }, set: { on in model.update { $0.removeFillers = on } }))
            }
        }
        .formStyle(.grouped)
    }
}

struct VocabularySettings: View {
    let model: AppModel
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
                    Text(count == 0 ? "ซาบูยังไม่รู้จักคำของคุณ" : "ซาบูจำคำของคุณได้ \(count) คำแล้ว").font(.headline)
                    Text("แก้คำที่ผิดจากเมนู “แก้ข้อความล่าสุด” หรือเพิ่มเองด้านล่าง").foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
            Section("ศัพท์ของฉัน") {
                ForEach(model.settings.vocabulary) { entry in
                    LabeledContent(entry.term) {
                        HStack {
                            Text(entry.aliases.joined(separator: ", ")).foregroundStyle(.secondary)
                            Button("ลบ \(entry.term)", systemImage: "trash") {
                                model.update { $0.vocabulary.removeAll { $0.term == entry.term } }
                            }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }
                }
                HStack {
                    TextField("อยากได้", text: $term, prompt: Text("Stripe"))
                    TextField("ที่มักได้", text: $aliases, prompt: Text("skype, สไตร"))
                    Button("เพิ่ม", action: add)
                        .disabled(term.trimmingCharacters(in: .whitespaces).isEmpty || newAliases.isEmpty)
                }
                .labelsHidden()
            }
            Section("ศัพท์ dev ที่มีมาให้") {
                Toggle("ใช้ชุดศัพท์ dev", isOn: Binding(
                    get: { model.settings.useDevVocabulary }, set: { on in model.update { $0.useDevVocabulary = on } }))
                if model.settings.useDevVocabulary {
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
                    Text("ยิ่งใช้ ยิ่งรู้ใจ").foregroundStyle(.secondary)
                }
            }
            Text("แปลงเสียงพูดเป็นข้อความบนเครื่องของคุณ โค้ดใช้สัญญาอนุญาต MIT")
            Divider()
            Text("โมเดลเสียง").font(.headline)
            Text("VISAI OpenSpeech โดย VISAI AI แปลงเป็น Core ML โดย tawankri ใช้สัญญาอนุญาต CC BY-SA 4.0 Zabu ใช้ไฟล์โมเดลโดยไม่ได้แก้ไข และรวมค่าสถิติเสียง (mel mean/std) จากโมเดลไว้ในแอป")
            Link("โมเดลต้นฉบับ", destination: URL(string: "https://huggingface.co/VISAI-AI/visai-openspeech-offline-flash-preview")!)
            Link("ไฟล์ Core ML", destination: URL(string: "https://huggingface.co/tawankri/visai-openspeech-flash-coreml")!)
            Link("CC BY-SA 4.0", destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
            Text("โมเดลเรียบเรียง").font(.headline)
            Text("Typhoon 2.5 โดย SCB 10X แปลงเป็น MLX โดย tawankri ใช้สัญญาอนุญาต Apache 2.0 ทำงานด้วย MLX และ mlx-swift-lm (MIT) กับ swift-transformers (Apache 2.0)")
            Link("ไฟล์ MLX", destination: URL(string: "https://huggingface.co/tawankri/typhoon2.5-qwen3-4b-mlx-4Bit")!)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
