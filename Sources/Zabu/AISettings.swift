import SwiftUI
import ZabuCore
import ZabuSystem

struct AISettings: View {
    let model: AppModel
    @State private var asksToForget = false

    var body: some View {
        let isTranslating = model.settings.rewriteMode == .translate
        let downloads = model.downloads(for: model.settings.rewriteMode)
        Form {
            Section {
                ZabuBanner(.writing) {
                    Text(L("พูดตามสบาย เดี๋ยวซาบูเรียบเรียงหรือแปลให้", "Talk freely. Zabu tidies it up or translates it.")).font(.headline)
                    Text(L("กดปุ่ม AI แทนปุ่มพูดปกติ ทุกอย่างทำในเครื่องนี้", "Press the AI key instead of the usual one. Everything stays on this Mac.")).foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
                if downloads.status != .ready {
                    LabeledContent(isTranslating ? L("ต้องดาวน์โหลดชุดแปลก่อน", "Needs the translation files") : L("ต้องดาวน์โหลดชุดเรียบเรียงก่อน", "Needs the rewriting files")) {
                        ModelDownloadView(downloads: downloads)
                    }
                } else if isTranslating, model.rewriting.status != .ready {
                    LabeledContent(L("มีชุดเรียบเรียงด้วยจะแปลประโยคที่พูดแก้ได้ถูกขึ้น", "With the rewriting files, sentences you corrected while talking translate better")) {
                        ModelDownloadView(downloads: model.rewriting)
                    }
                }
            }
            Section(L("ปุ่ม AI", "AI key")) { AIKeyPicker(model: model) }
            Section(L("โหมด", "Mode")) {
                Picker(L("โหมด", "Mode"), selection: Binding(
                    get: { model.settings.rewriteMode }, set: { mode in model.update { $0.rewriteMode = mode } })
                ) {
                    ForEach(RewriteMode.allCases, id: \.self) { mode in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(mode.name)
                                if mode.isExperimental {
                                    Text(L("ทดลอง", "Experimental")).font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(.quaternary, in: .capsule)
                                }
                            }
                            Text(mode.example(ending: model.settings.politeEnding)).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                        .tag(mode)
                    }
                }
                .pickerStyle(.radioGroup).labelsHidden()
                Text(L("จากที่พูดว่า “เออ ส่งงานวันจันทร์ เอ้ย วันอังคารนะ”", "When you say “เออ ส่งงานวันจันทร์ เอ้ย วันอังคารนะ”")).font(.caption).foregroundStyle(.secondary)
                Picker(L("ลงท้ายประโยคในโหมดสุภาพ", "Sentence ending in Polite mode"), selection: Binding(
                    get: { model.settings.politeEnding }, set: { ending in model.update { $0.politeEnding = ending } })
                ) {
                    Text(L("ไม่ใส่", "None")).tag(PoliteEnding.none)
                    Text("ครับ").tag(PoliteEnding.khrap)
                    Text("ค่ะ").tag(PoliteEnding.kha)
                }
                .disabled(model.settings.rewriteMode != .polite)
            }
            Section(L("ตัวอย่างที่ซาบูจำ", "Examples Zabu remembers")) {
                if model.examplesNotSaved {
                    Label(L("บันทึกไม่สำเร็จ ตรวจพื้นที่ว่างในเครื่อง", "Could not save. Check the free space on this Mac."), systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
                if model.examplesAreSetAside {
                    Label(L("ไฟล์ตัวอย่างเดิมเสียหาย ซาบูแยกเก็บไว้ กด “ลบทั้งหมด” เพื่อลบไฟล์นั้น", "The old examples file is damaged. Zabu set it aside. “Delete all” removes it."), systemImage: "exclamationmark.triangle")
                }
                if model.examples.isEmpty { Text(L("ยังไม่มี แก้ผลของ AI ได้จากปุ่มดินสอในประวัติ", "None yet. Correct an AI result with the pencil in the history.")).foregroundStyle(.secondary) }
                ForEach(RewriteMode.allCases, id: \.self) { mode in
                    ForEach(model.examples.filter { $0.mode == mode }) { example in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(example.label).font(.caption).foregroundStyle(.secondary)
                                Text(example.written).lineLimit(2)
                                Text(L("จาก “\(example.spoken)”", "From “\(example.spoken)”")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button(L("ลบตัวอย่าง", "Delete example"), systemImage: "trash") { model.forgetExample(example.id) }
                                .labelStyle(.iconOnly).buttonStyle(.borderless).help(L("ลบตัวอย่าง", "Delete example"))
                        }
                    }
                }
                if !model.examples.isEmpty || model.examplesAreSetAside {
                    Button(L("ลบทั้งหมด…", "Delete all…"), role: .destructive) { asksToForget = true }
                }
                Text(L("เก็บ 3 ตัวอย่างล่าสุดของแต่ละโหมดและคำลงท้ายไว้ในเครื่องนี้ ให้ AI ดูเป็นแนวทาง ถ้ายาวรวมกันเกิน 1,000 ตัวอักษรจะใช้เฉพาะอันใหม่ โหมดแปลอังกฤษไม่ใช้ตัวอย่าง เพราะทดลองแล้วแปลแย่ลง", "Keeps the 3 latest examples of each mode and sentence ending on this Mac. The AI looks at them as a guide. Past 1,000 characters in total, only the newer ones are used. To English uses none, because they made translations worse in tests."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Text(L("AI อาจเข้าใจผิดได้ ถ้าตัวเลขหรือคำอังกฤษไม่ตรงกับที่พูด ซาบูจะเตือน ข้อความเดิมดูได้ในประวัติ", "AI can get things wrong. Zabu warns you when numbers or English words differ from what you said. The original text is in the history."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(L("ลบตัวอย่างทั้งหมดไหม", "Delete all examples?"), isPresented: $asksToForget) {
            Button(L("ลบทั้งหมด", "Delete all"), role: .destructive) { model.forgetAllExamples() }
            Button(L("ยกเลิก", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("กู้คืนไม่ได้", "This cannot be undone."))
        }
    }
}

extension RewriteExample {
    /// Polite examples are only used together with their own ending.
    var label: String {
        guard mode == .polite else { return mode.name }
        return switch ending {
        case .none: mode.name
        case .khrap: "\(mode.name) · " + "ครับ"
        case .kha: "\(mode.name) · " + "ค่ะ"
        }
    }
}

private extension RewriteMode {
    func example(ending: PoliteEnding) -> String {
        switch self {
        case .prompt: "ส่งงานวันอังคาร"
        case .polite:
            switch ending {
            case .none: "รบกวนส่งงานวันอังคาร"
            case .khrap: "รบกวนส่งงานวันอังคารนะครับ"
            case .kha: "รบกวนส่งงานวันอังคารนะคะ"
            }
        case .casual: "ส่งงานวันอังคารนะ"
        case .formal: "โปรดส่งงานภายในวันอังคาร"
        case .translate: "Please send the work on Tuesday."
        }
    }
}
